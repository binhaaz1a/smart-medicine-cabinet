import argparse
import csv
import json
import os
import queue
import time
from collections import Counter, deque
from pathlib import Path

import cv2
import numpy as np
import paho.mqtt.client as mqtt
from dotenv import load_dotenv

from face_utils import load_models, embed

BASE = Path(__file__).parent
load_dotenv(BASE / ".env")

MQTT_HOST = os.getenv("MQTT_HOST", "localhost")
MQTT_PORT = int(os.getenv("MQTT_PORT", "1883"))
MQTT_USER = os.getenv("MQTT_USER", "medcab")
MQTT_PASS = os.getenv("MQTT_PASS", "")
DEVICE_ID = os.getenv("DEVICE_ID", "cabinet01")
TOPIC = f"medcab/{DEVICE_ID}"

CAM_INDEX = 0
FLIP = 1                 # dùng đúng giá trị như trong enroll.py
FRAME_W, FRAME_H = 640, 480

THRESHOLD = 0.40          # ngưỡng cosine, chọn từ eval_one_user.py
VOTE_WINDOW = 5           # xét 5 khung hình gần nhất có mặt
VOTE_NEED = 3             # cần ít nhất 3 khung đạt ngưỡng cho cùng một người
AUTH_TIMEOUT_S = 30       # thời gian chờ xác thực mặc định

TEMPLATE_DIR = BASE / "data" / "templates"
AUTH_LOG = BASE / "data" / "auth_log.csv"


# ---------- Mẫu nhận diện ----------
def build_template(name, detector, recognizer):
    folder = BASE / "data" / "enroll" / name
    feats = []
    for p in sorted(folder.glob("*.jpg")):
        img = cv2.imread(str(p))
        f = None if img is None else embed(detector, recognizer, img)
        if f is not None:
            feats.append(f)
    if len(feats) < 10:
        raise SystemExit(f"Chi co {len(feats)} anh hop le trong {folder}, can it nhat 10.")
    t = np.mean(feats, axis=0)
    t /= np.linalg.norm(t)
    TEMPLATE_DIR.mkdir(parents=True, exist_ok=True)
    np.save(TEMPLATE_DIR / f"{name}.npy", t)
    print(f"Da tao mau '{name}' tu {len(feats)} anh -> {TEMPLATE_DIR / (name + '.npy')}")


def load_templates():
    return {p.stem: np.load(p) for p in sorted(TEMPLATE_DIR.glob("*.npy"))}


# ---------- Xác thực khuôn mặt ----------
def verify(detector, recognizer, templates, timeout_s, show=False):
    cap = cv2.VideoCapture(CAM_INDEX, cv2.CAP_DSHOW)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, FRAME_W)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, FRAME_H)
    if not cap.isOpened():
        return {"result": "fail", "reason": "camera", "score": 0.0, "user": None, "frames": 0}

    names = list(templates)
    mat = np.stack([templates[n] for n in names])
    recent = deque(maxlen=VOTE_WINDOW)     # (tên người nếu đạt ngưỡng, điểm)
    best, frames, start = -1.0, 0, time.time()
    result = None

    try:
        while time.time() - start < timeout_s:
            ok, frame = cap.read()
            if not ok:
                time.sleep(0.05)
                continue
            if FLIP is not None:
                frame = cv2.flip(frame, FLIP)

            feat = embed(detector, recognizer, frame)
            label = "Khong thay mat"
            if feat is not None:
                frames += 1
                sims = mat @ feat
                k = int(np.argmax(sims))
                score = float(sims[k])
                best = max(best, score)
                recent.append((names[k] if score >= THRESHOLD else None, score))
                label = f"Diem: {score:.2f} (nguong {THRESHOLD})"

                passed = Counter(u for u, _ in recent if u)
                if passed:
                    user, cnt = passed.most_common(1)[0]
                    if cnt >= VOTE_NEED:
                        mean_score = float(np.mean([s for u, s in recent if u == user]))
                        result = {"result": "ok", "reason": "", "score": mean_score,
                                  "user": user, "frames": frames}
                        break

            if show:
                cv2.putText(frame, label, (10, 25), cv2.FONT_HERSHEY_SIMPLEX,
                            0.6, (0, 255, 0), 2)
                cv2.imshow("Xac thuc", frame)
                if cv2.waitKey(1) & 0xFF == ord("q"):
                    break
    finally:
        cap.release()
        cv2.destroyAllWindows()

        if result is None:
            reason = "no_face" if frames == 0 else "timeout"
            result = {"result": "fail", "reason": reason, "score": max(best, 0.0),
                  "user": None, "frames": frames}
    return result

def log_auth(event_id, res, elapsed):
    AUTH_LOG.parent.mkdir(parents=True, exist_ok=True)
    new = not AUTH_LOG.exists()
    with open(AUTH_LOG, "a", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        if new:
            w.writerow(["ts", "event_id", "result", "reason", "user", "score", "frames", "elapsed_s"])
        w.writerow([int(time.time()), event_id, res["result"], res["reason"], res["user"],
                    f"{res['score']:.3f}", res["frames"], f"{elapsed:.1f}"])


# ---------- MQTT ----------
def run_service(detector, recognizer, templates):
    events = queue.Queue()
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    client.username_pw_set(MQTT_USER, MQTT_PASS)
    client.reconnect_delay_set(1, 30)
    client.will_set(f"{TOPIC}/svc/status", json.dumps({"online": False}), qos=1, retain=True)

    def on_connect(c, userdata, flags, reason_code, properties):
        print("MQTT:", reason_code)
        if not reason_code.is_failure:
            c.subscribe(f"{TOPIC}/due", qos=1)      # đăng ký lại mỗi lần kết nối lại
            c.publish(f"{TOPIC}/svc/status", json.dumps({"online": True}), qos=1, retain=True)

    def on_message(c, userdata, msg):
        try:
            events.put(json.loads(msg.payload.decode()))
        except (ValueError, UnicodeDecodeError):
            print("Bo qua tin khong phai JSON tren", msg.topic)

    client.on_connect = on_connect
    client.on_message = on_message
    client.connect_async(MQTT_HOST, MQTT_PORT, keepalive=30)
    client.loop_start()
    print(f"Dich vu dang chay, cho tin '{TOPIC}/due' (Ctrl+C de dung)")

    handled = deque(maxlen=50)
    try:
        while True:
            try:
                data = events.get(timeout=1)
            except queue.Empty:
                continue

            event_id = data.get("event_id")
            if not event_id:
                print("Bo qua: tin due khong co event_id")
                continue
            if event_id in handled:
                print("Bo qua: event_id trung", event_id)
                continue
            handled.append(event_id)

            due_ts, win = data.get("due_ts"), data.get("window_min")
            if due_ts and win and time.time() > due_ts + win * 60:
                print("Bo qua: da qua han", event_id)
                continue

            timeout_s = float(data.get("auth_timeout_s", AUTH_TIMEOUT_S))
            print(f"Bat dau xac thuc {event_id} (toi da {timeout_s:.0f}s)")
            t0 = time.time()
            res = verify(detector, recognizer, templates, timeout_s)
            elapsed = time.time() - t0

            payload = {"event_id": event_id, "result": res["result"], "reason": res["reason"],
                       "user": res["user"], "score": round(res["score"], 3),
                       "ts": int(time.time())}
            client.publish(f"{TOPIC}/auth", json.dumps(payload), qos=1)
            log_auth(event_id, res, elapsed)
            print("->", payload)
    except KeyboardInterrupt:
        print("\nDang dung...")
    finally:
        info = client.publish(f"{TOPIC}/svc/status", json.dumps({"online": False}),
                              qos=1, retain=True)
        info.wait_for_publish(timeout=2)
        client.loop_stop()
        client.disconnect()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--enroll", metavar="TEN", help="tao mau tu data/enroll/TEN roi thoat")
    ap.add_argument("--once", action="store_true",
                    help="thu mot lan voi cua so xem truc tiep, khong dung MQTT")
    args = ap.parse_args()

    detector, recognizer = load_models()
    if args.enroll:
        build_template(args.enroll, detector, recognizer)
        return

    templates = load_templates()
    if not templates:
        raise SystemExit("Chua co mau. Chay: python face_service.py --enroll binh")
    print("Da nap mau cua:", list(templates))

    if args.once:
        print(verify(detector, recognizer, templates, AUTH_TIMEOUT_S, show=True))
        return
    run_service(detector, recognizer, templates)


if __name__ == "__main__":
    main()