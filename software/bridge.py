import argparse
import csv
import json
import os
import queue
import smtplib
import threading
import time
from collections import deque
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
from pathlib import Path

import paho.mqtt.client as mqtt
from dotenv import load_dotenv

BASE = Path(__file__).parent
load_dotenv(BASE / ".env")

MQTT_HOST = os.getenv("MQTT_HOST", "localhost")
MQTT_PORT = int(os.getenv("MQTT_PORT", "1883"))
MQTT_USER = os.getenv("MQTT_USER", "medcab")
MQTT_PASS = os.getenv("MQTT_PASS", "")
DEVICE_ID = os.getenv("DEVICE_ID", "cabinet01")
TOPIC = f"medcab/{DEVICE_ID}"

SMTP_HOST, SMTP_PORT = "smtp.gmail.com", 465
SMTP_USER = os.getenv("SMTP_USER", "")
SMTP_PASS = os.getenv("SMTP_PASS", "")
ALERT_TO = os.getenv("ALERT_TO", "")

VN_TZ = timezone(timedelta(hours=7))
EVENTS_CSV = BASE / "data" / "events.csv"
VITALS_CSV = BASE / "data" / "vitals.csv"

ALERT_EVENTS = {"missed", "button_override"}   # loại sự kiện cần gửi email
# Ngưỡng tham khảo cho cảnh báo sinh hiệu (nên đối chiếu tài liệu/giảng viên trước khi chốt)
HR_LOW, HR_HIGH, SPO2_LOW = 50, 120, 92
VITALS_COOLDOWN_S = 600                        # tối đa 1 email mỗi 10 phút cho mỗi loại

dues = {}                                      # event_id -> nội dung tin due gần nhất
seen = deque(maxlen=200)                       # chống xử lý trùng khi MQTT gửi lặp (QoS 1)
last_vitals_alert = {}
outbox = queue.Queue()


def local_time(ts=None):
    return datetime.fromtimestamp(ts or time.time(), VN_TZ)


def append_row(path, header, row):
    path.parent.mkdir(parents=True, exist_ok=True)
    new = not path.exists()
    # utf-8-sig để Excel mở file tiếng Việt không bị lỗi font
    with open(path, "a", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        if new:
            w.writerow(header)
        w.writerow(row)


# ---------- Gửi email ----------
def send_email(subject, body):
    if not (SMTP_USER and SMTP_PASS and ALERT_TO):
        print(f"[CHUA CAU HINH EMAIL] {subject}: {body}")
        return False
    try:
        msg = EmailMessage()
        msg["Subject"] = subject
        msg["From"] = SMTP_USER
        msg["To"] = ALERT_TO
        msg.set_content(body)
        with smtplib.SMTP_SSL(SMTP_HOST, SMTP_PORT, timeout=20) as s:
            s.login(SMTP_USER, SMTP_PASS)
            s.send_message(msg)
        print("Da gui email:", subject)
        return True
    except Exception as e:      # chỉ in tên lỗi, tránh lộ thông tin đăng nhập
        print("Gui email that bai:", type(e).__name__,
              "- kiem tra SMTP_USER / SMTP_PASS (mat khau ung dung) va ket noi mang")
        return False


def email_worker():
    while True:
        subject, body = outbox.get()
        send_email(subject, body)


def notify(subject, body):
    print(f"[CANH BAO] {subject}: {body}")
    outbox.put((f"[Tủ thuốc] {subject}", body))


# ---------- Xử lý từng loại tin ----------
def handle_due(data, retained):
    event_id = data.get("event_id")
    if not event_id:
        return
    dues[event_id] = data
    append_row(EVENTS_CSV, EVENTS_HEADER,
               [local_time(data.get("due_ts")).isoformat(timespec="seconds"), "due", event_id,
                "due", data.get("slot", ""), data.get("med", ""), json.dumps(data, ensure_ascii=False)])


def handle_event(data, retained):
    event_id, etype = data.get("event_id", ""), data.get("type", "")
    key = ("event", event_id, etype)
    if key in seen:
        return
    seen.append(key)
    info = dues.get(event_id, {})
    slot, med = info.get("slot", ""), info.get("med", "")
    t = local_time(data.get("ts"))
    append_row(EVENTS_CSV, EVENTS_HEADER,
               [t.isoformat(timespec="seconds"), "event", event_id, etype, slot, med,
                json.dumps(data, ensure_ascii=False)])

    if etype in ALERT_EVENTS:
        due_text = local_time(info["due_ts"]).strftime("%H:%M %d/%m") if info.get("due_ts") else "không rõ"
        if etype == "missed":
            notify("Bỏ lỡ liều thuốc",
                   f"Người dùng chưa lấy thuốc buổi '{slot}' (thuốc: {med}).\n"
                   f"Giờ hẹn: {due_text}.\nGhi nhận lúc: {t.strftime('%H:%M:%S %d/%m/%Y')}.")
        else:
            notify("Lấy thuốc bằng nút dự phòng",
                   f"Liều thuốc buổi '{slot}' được cấp bằng nút bấm, khuôn mặt chưa được xác thực.\n"
                   f"Ghi nhận lúc: {t.strftime('%H:%M:%S %d/%m/%Y')}.")


def handle_auth(data, retained):
    key = ("auth", data.get("event_id", ""), data.get("result", ""))
    if key in seen:
        return
    seen.append(key)
    info = dues.get(data.get("event_id", ""), {})
    append_row(EVENTS_CSV, EVENTS_HEADER,
               [local_time(data.get("ts")).isoformat(timespec="seconds"), "auth",
                data.get("event_id", ""), data.get("result", ""), info.get("slot", ""),
                info.get("med", ""), json.dumps(data, ensure_ascii=False)])


def handle_vitals(data, retained):
    hr, spo2, valid = data.get("hr"), data.get("spo2"), bool(data.get("valid", False))
     # Số đo vô lý (SpO2 > 100, nhịp tim ngoài 30-220) coi như đo lỗi, không cảnh báo
    try:
        if hr is not None and not (30 <= float(hr) <= 220):
            valid = False
        if spo2 is not None and not (50 <= float(spo2) <= 100):
            valid = False
    except (TypeError, ValueError):
        valid = False
    t = local_time(data.get("ts"))
    append_row(VITALS_CSV, ["time", "hr", "spo2", "valid"],
               [t.isoformat(timespec="seconds"), hr, spo2, valid])
    if not valid:
        return
    problems = []
    if hr is not None and (hr < HR_LOW or hr > HR_HIGH):
        problems.append(("hr", f"Nhịp tim {hr} bpm"))
    if spo2 is not None and spo2 < SPO2_LOW:
        problems.append(("spo2", f"SpO2 {spo2}%"))
    now = time.time()
    due_now = [text for kind, text in problems
               if now - last_vitals_alert.get(kind, 0) >= VITALS_COOLDOWN_S]
    if due_now:
        for kind, _ in problems:
            last_vitals_alert[kind] = now
        notify("Chỉ số sinh hiệu bất thường",
               "; ".join(due_now) + f".\nĐo lúc {t.strftime('%H:%M:%S %d/%m/%Y')}.\n"
               "Đây chỉ là cảnh báo tham khảo từ cảm biến của đồ án, không phải chẩn đoán y tế.")


def handle_status(data, retained):
    online = data.get("online")
    append_row(EVENTS_CSV, EVENTS_HEADER,
               [local_time().isoformat(timespec="seconds"), "status", "", "online" if online else "offline",
                "", "", json.dumps(data, ensure_ascii=False)])
    # tin retained lúc vừa khởi động chỉ là trạng thái cũ, không phải sự kiện mới
    if online is False and not retained:
        notify("Tủ thuốc mất kết nối",
               "ESP32 đã ngắt kết nối khỏi hệ thống. Người dùng vẫn lấy thuốc được bằng chế độ dự phòng.")


EVENTS_HEADER = ["time", "kind", "event_id", "type", "slot", "med", "detail"]
HANDLERS = {"due": handle_due, "event": handle_event, "auth": handle_auth,
            "vitals": handle_vitals, "status": handle_status}


# ---------- MQTT ----------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--test-email", action="store_true", help="gui thu mot email roi thoat")
    args = ap.parse_args()

    if args.test_email:
        ok = send_email("[Tủ thuốc] Thử nghiệm", "Nếu bạn đọc được email này thì cấu hình SMTP đã đúng.")
        print("Thanh cong" if ok else "That bai")
        return

    threading.Thread(target=email_worker, daemon=True).start()

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    client.username_pw_set(MQTT_USER, MQTT_PASS)
    client.reconnect_delay_set(1, 30)

    def on_connect(c, userdata, flags, reason_code, properties):
        print("MQTT:", reason_code)
        if not reason_code.is_failure:
            c.subscribe(f"{TOPIC}/#", qos=1)

    def on_message(c, userdata, msg):
        prefix = TOPIC + "/"
        if not msg.topic.startswith(prefix):
            return
        fn = HANDLERS.get(msg.topic[len(prefix):])
        if fn is None:
            return
        try:
            data = json.loads(msg.payload.decode())
        except (ValueError, UnicodeDecodeError):
            print("Bo qua tin khong phai JSON:", msg.topic)
            return
        if isinstance(data, dict):
            fn(data, msg.retain)

    client.on_connect = on_connect
    client.on_message = on_message
    client.connect_async(MQTT_HOST, MQTT_PORT, keepalive=30)
    client.loop_start()
    print(f"Bridge dang chay, nghe '{TOPIC}/#' (Ctrl+C de dung)")
    try:
        while True:
            time.sleep(1)
    except KeyboardInterrupt:
        print("\nDang dung...")
    finally:
        client.loop_stop()
        client.disconnect()


if __name__ == "__main__":
    main()