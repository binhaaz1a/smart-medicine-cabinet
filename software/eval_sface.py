from pathlib import Path

import cv2
import numpy as np

BASE = Path(__file__).parent
DET_MODEL = BASE / "models" / "face_detection_yunet_2023mar.onnx"
REC_MODEL = BASE / "models" / "face_recognition_sface_2021dec.onnx"
DATA_DIR = BASE / "data" / "enroll"
OUT_DIR = BASE / "data"
OFFICIAL_THRESHOLD = 0.363   # ngưỡng cosine do OpenCV khuyến nghị


def extract_all(detector, recognizer):
    names, files, sessions, feats = [], [], [], []
    for person_dir in sorted(p for p in DATA_DIR.iterdir() if p.is_dir()):
        for img_path in sorted(person_dir.glob("*.jpg")):
            img = cv2.imread(str(img_path))
            if img is None:
                print("Khong doc duoc:", img_path.name)
                continue
            h, w = img.shape[:2]
            detector.setInputSize((w, h))
            _, faces = detector.detect(img)
            if faces is None or len(faces) != 1:
                print("Bo qua (khong dung 1 khuon mat):", img_path.name)
                continue
            aligned = recognizer.alignCrop(img, faces[0])      # căn chỉnh về 112x112
            feat = recognizer.feature(aligned).flatten().astype(np.float32)
            feat /= np.linalg.norm(feat)                        # chuẩn hóa để cosine = tích vô hướng
            names.append(person_dir.name)
            files.append(img_path.name)
            sessions.append(img_path.name.split("_")[0])       # tên đợt chụp (sang, toi, ...)
            feats.append(feat)
    return names, files, sessions, np.stack(feats)


def summary(label, arr):
    arr = np.array(arr)
    if len(arr) == 0:
        print(f"{label}: (khong co cap nao)")
        return
    print(f"{label}: n={len(arr)}  trung binh={arr.mean():.3f}  "
          f"nho nhat={arr.min():.3f}  lon nhat={arr.max():.3f}")


def main():
    for p in (DET_MODEL, REC_MODEL):
        if not p.exists():
            raise SystemExit(f"Khong tim thay mo hinh: {p}")
    if not DATA_DIR.exists():
        raise SystemExit("Chua co du lieu trong data/enroll. Hay chay enroll.py truoc.")

    detector = cv2.FaceDetectorYN.create(str(DET_MODEL), "", (320, 320), 0.8, 0.3, 5000)
    recognizer = cv2.FaceRecognizerSF.create(str(REC_MODEL), "")

    names, files, sessions, feats = extract_all(detector, recognizer)
    print(f"\nDa trich xuat {len(names)} anh, {len(set(names))} nguoi: {sorted(set(names))}\n")
    np.savez(OUT_DIR / "embeddings.npz", names=names, files=files,
             sessions=sessions, feats=feats)

    sim = feats @ feats.T
    same_session, cross_session, impostor = [], [], []
    detail = []   # (điểm, loại, file i, file j) để soi ảnh lỗi
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            s = float(sim[i, j])
            if names[i] != names[j]:
                impostor.append(s)
                detail.append((s, "khac nguoi", files[i], files[j]))
            elif sessions[i] != sessions[j]:
                cross_session.append(s)
                detail.append((s, "cung nguoi", files[i], files[j]))
            else:
                same_session.append(s)
                detail.append((s, "cung nguoi", files[i], files[j]))

    genuine_all = same_session + cross_session
    summary("Cung nguoi, cung dot chup ", same_session)
    summary("Cung nguoi, khac dot chup ", cross_session)
    summary("Khac nguoi                ", impostor)

    if not impostor:
        raise SystemExit("\nCan it nhat 2 nguoi de tinh FAR. Hay thu them anh nguoi thu hai.")

    # Dùng cặp khác đợt chụp nếu đủ nhiều vì sát thực tế hơn
    genuine = np.array(cross_session if len(cross_session) >= 20 else genuine_all)
    impostor = np.array(impostor)
    print("\nFRR tinh tren:", "cap cung nguoi KHAC dot chup" if len(cross_session) >= 20
          else "tat ca cap cung nguoi (nen thu them dot chup khac dieu kien)")

    thresholds = np.arange(0.20, 0.80, 0.01)
    rows = []
    for t in thresholds:
        far = float((impostor >= t).mean())
        frr = float((genuine < t).mean())
        rows.append((t, far, frr))

    with open(OUT_DIR / "eval_sface.csv", "w", encoding="utf-8") as f:
        f.write("threshold,FAR,FRR\n")
        for t, far, frr in rows:
            f.write(f"{t:.2f},{far:.4f},{frr:.4f}\n")

    print("\nNguong | FAR    | FRR")
    show = {0.30, 0.363, 0.40, 0.45, 0.50, 0.55, 0.60}
    for t, far, frr in rows:
        if any(abs(t - s) < 0.005 for s in show):
            print(f"{t:.3f}  | {far:6.1%} | {frr:6.1%}")
    print(f"{OFFICIAL_THRESHOLD:.3f}  | {(impostor >= OFFICIAL_THRESHOLD).mean():6.1%} | "
          f"{(genuine < OFFICIAL_THRESHOLD).mean():6.1%}   <- nguong khuyen nghi cua OpenCV")

    eer = min(rows, key=lambda r: abs(r[1] - r[2]))
    print(f"\nDiem FAR ~ FRR (EER): nguong ~ {eer[0]:.2f}, loi ~ {(eer[1] + eer[2]) / 2:.1%}")

    detail.sort(key=lambda d: d[0])
    print("\n3 cap CUNG nguoi co diem THAP nhat (xem lai anh):")
    for d in [x for x in detail if x[1] == "cung nguoi"][:3]:
        print(f"  {d[0]:.3f}  {d[2]}  vs  {d[3]}")
    print("3 cap KHAC nguoi co diem CAO nhat (nguy co nham):")
    for d in [x for x in detail if x[1] == "khac nguoi"][-3:]:
        print(f"  {d[0]:.3f}  {d[2]}  vs  {d[3]}")


if __name__ == "__main__":
    main()