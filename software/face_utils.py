from pathlib import Path

import cv2
import numpy as np

BASE = Path(__file__).parent
DET_MODEL = BASE / "models" / "face_detection_yunet_2023mar.onnx"
REC_MODEL = BASE / "models" / "face_recognition_sface_2021dec.onnx"


def load_models():
    for p in (DET_MODEL, REC_MODEL):
        if not p.exists():
            raise SystemExit(f"Khong tim thay mo hinh: {p}")
    detector = cv2.FaceDetectorYN.create(str(DET_MODEL), "", (320, 320), 0.8, 0.3, 5000)
    recognizer = cv2.FaceRecognizerSF.create(str(REC_MODEL), "")
    return detector, recognizer


def embed(detector, recognizer, img):
    """Trả về vector đặc trưng đã chuẩn hóa, hoặc None nếu không thấy mặt."""
    h, w = img.shape[:2]
    detector.setInputSize((w, h))
    _, faces = detector.detect(img)
    if faces is None or len(faces) == 0:
        return None
    face = faces[int(np.argmax(faces[:, 14]))]      # lấy khuôn mặt có độ tin cậy cao nhất
    aligned = recognizer.alignCrop(img, face)       # căn chỉnh về 112x112
    feat = recognizer.feature(aligned).flatten().astype(np.float32)
    return feat / np.linalg.norm(feat)              # chuẩn hóa: tích vô hướng = cosine