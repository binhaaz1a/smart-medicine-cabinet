import argparse
import csv
import re
import time
from pathlib import Path

import cv2

BASE = Path(__file__).parent
MODEL = BASE / "models" / "face_detection_yunet_2023mar.onnx"
DATA_DIR = BASE / "data" / "enroll"

CAM_INDEX = 0
FLIP = 1            # dùng đúng giá trị như trong face_detect_test.py (1, 0, -1 hoặc None)
FRAME_W, FRAME_H = 640, 480

# Ngưỡng chất lượng (có thể chỉnh sau khi thử)
MIN_SCORE = 0.90     # độ tin cậy của YuNet
MIN_FACE_W = 100     # chiều rộng khuôn mặt tối thiểu (pixel)
MIN_SHARPNESS = 40.0 # độ nét (phương sai Laplacian); xem số hiển thị rồi chỉnh
MARGIN = 5           # mặt không được sát mép khung hình

# Lưu ý: cv2.putText không hiển thị được chữ có dấu, nên nhãn viết không dấu
POSES = [
    ("thang",  "Nhin thang vao camera",         5),
    ("ben_trai", "Quay mat nhe sang trai",    3),
    ("ben_phai", "Quay mat nhe sang phai", 3),
    ("ngua",   "Ngang nhe mat len ",             2),
    ("cui",    "Cui nhe mat xuong ",             2),
    ("cuoi",   "Bieu cam tu nhien / cuoi",      3),
]


def check_quality(frame, face):
    """Trả về (đạt hay không, thông báo, độ nét)."""
    h, w = frame.shape[:2]
    x, y, bw, bh = face[:4].astype(int)
    score = float(face[14])

    if score < MIN_SCORE:
        return False, f"Do tin cay thap ({score:.2f})", 0.0
    if bw < MIN_FACE_W:
        return False, "Mat qua nho, hay lai gan camera", 0.0
    if x < MARGIN or y < MARGIN or x + bw > w - MARGIN or y + bh > h - MARGIN:
        return False, "Mat bi cat o mep khung hinh", 0.0

    crop = frame[y:y + bh, x:x + bw]
    gray = cv2.cvtColor(crop, cv2.COLOR_BGR2GRAY)
    sharp = float(cv2.Laplacian(gray, cv2.CV_64F).var())
    if sharp < MIN_SHARPNESS:
        return False, f"Anh bi mo ({sharp:.0f}), giu yen", sharp
    return True, "OK - nhan SPACE de chup", sharp


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("name", help="ten nguoi, chi gom chu thuong khong dau, so, gach duoi")
    parser.add_argument("--session", default="s1", help="nhan dot chup, vi du: sang, toi, kinh")
    args = parser.parse_args()

    if not re.fullmatch(r"[a-z0-9_]+", args.name):
        raise SystemExit("Ten chi duoc gom chu thuong khong dau, so va gach duoi (vi du: binh)")
    if not MODEL.exists():
        raise SystemExit(f"Khong tim thay mo hinh: {MODEL}")

    out_dir = DATA_DIR / args.name
    out_dir.mkdir(parents=True, exist_ok=True)
    meta_path = out_dir / "meta.csv"
    new_meta = not meta_path.exists()

    cap = cv2.VideoCapture(CAM_INDEX, cv2.CAP_DSHOW)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, FRAME_W)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, FRAME_H)
    if not cap.isOpened():
        raise SystemExit("Khong mo duoc webcam")
    ok, frame = cap.read()
    if not ok:
        raise SystemExit("Khong doc duoc anh tu webcam")
    h, w = frame.shape[:2]
    print(f"Do phan giai camera: {w}x{h}")

    detector = cv2.FaceDetectorYN.create(str(MODEL), "", (w, h), 0.8, 0.3, 5000)

    pose_idx, taken = 0, 0
    total_saved = 0

    with open(meta_path, "a", newline="", encoding="utf-8") as f_meta:
        writer = csv.writer(f_meta)
        if new_meta:
            writer.writerow(["file", "session", "pose", "score", "face_w", "sharpness", "timestamp"])

        while pose_idx < len(POSES):
            ok, frame = cap.read()
            if not ok:
                break
            if FLIP is not None:
                frame = cv2.flip(frame, FLIP)

            _, faces = detector.detect(frame)
            display = frame.copy()   # vẽ lên bản sao, ảnh lưu ra luôn sạch

            pose_key, pose_text, target = POSES[pose_idx]
            good, msg, sharp = False, "Khong thay khuon mat", 0.0
            face = None

            if faces is not None:
                if len(faces) > 1:
                    msg = "Co nhieu hon 1 khuon mat"
                else:
                    face = faces[0]
                    good, msg, sharp = check_quality(frame, face)
                    x, y, bw, bh = face[:4].astype(int)
                    color = (0, 255, 0) if good else (0, 0, 255)
                    cv2.rectangle(display, (x, y), (x + bw, y + bh), color, 2)

            color = (0, 255, 0) if good else (0, 0, 255)
            cv2.putText(display, f"[{pose_idx + 1}/{len(POSES)}] {pose_text}  ({taken}/{target})",
                        (10, 25), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 2)
            cv2.putText(display, msg, (10, 55), cv2.FONT_HERSHEY_SIMPLEX, 0.6, color, 2)
            cv2.putText(display, "SPACE: chup | N: bo qua tu the | Q: thoat",
                        (10, h - 12), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (200, 200, 200), 1)
            cv2.imshow("Thu anh mau", display)

            key = cv2.waitKey(1) & 0xFF
            if key == ord("q"):
                break
            elif key == ord("n"):
                pose_idx, taken = pose_idx + 1, 0
            elif key == 32 and good:   # phím SPACE
                ts = int(time.time() * 1000)
                fname = f"{args.session}_{pose_key}_{ts}.jpg"
                cv2.imwrite(str(out_dir / fname), frame)
                writer.writerow([fname, args.session, pose_key, f"{face[14]:.3f}",
                                 int(face[2]), f"{sharp:.1f}", ts])
                f_meta.flush()
                taken += 1
                total_saved += 1
                if taken >= target:
                    pose_idx, taken = pose_idx + 1, 0

    cap.release()
    cv2.destroyAllWindows()
    print(f"Da luu {total_saved} anh vao {out_dir}")


if __name__ == "__main__":
    main()