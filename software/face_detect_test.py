import cv2
from pathlib import Path

# Đường dẫn tới mô hình, tính từ vị trí của file này
MODEL = Path(__file__).parent / "models" / "face_detection_yunet_2023mar.onnx"
if not MODEL.exists():
    raise SystemExit(f"Không tìm thấy mô hình: {MODEL}")

cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)
if not cap.isOpened():
    raise SystemExit("Không mở được webcam")

ok, frame = cap.read()
if not ok:
    raise SystemExit("Không đọc được ảnh từ webcam")
h, w = frame.shape[:2]

# Tham số: mô hình, cấu hình (để trống), kích thước ảnh,
# ngưỡng tin cậy, ngưỡng NMS, số khung hình tối đa giữ lại
detector = cv2.FaceDetectorYN.create(str(MODEL), "", (w, h), 0.8, 0.3, 5000)

while True:
    ok, frame = cap.read()
    if not ok:
        break
    frame = cv2.flip(frame, 1)   
    _, faces = detector.detect(frame)  # faces là None nếu không thấy mặt

    if faces is not None:
        for f in faces:
            x, y, bw, bh = f[:4].astype(int)
            score = f[14]
            cv2.rectangle(frame, (x, y), (x + bw, y + bh), (0, 255, 0), 2)
            cv2.putText(frame, f"{score:.2f}", (x, y - 8),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 0), 2)
            # 5 điểm mốc: hai mắt, mũi, hai khóe miệng
            for i in range(5):
                px, py = int(f[4 + 2 * i]), int(f[5 + 2 * i])
                cv2.circle(frame, (px, py), 3, (0, 0, 255), -1)

    cv2.imshow("YuNet", frame)
    if cv2.waitKey(1) & 0xFF == ord("q"):
        break

cap.release()
cv2.destroyAllWindows()