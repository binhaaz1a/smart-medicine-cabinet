import argparse
from pathlib import Path

import cv2
import numpy as np

from face_utils import load_models, embed

BASE = Path(__file__).parent
ENROLL_DIR = BASE / "data" / "enroll"
LFW_FEATS = BASE / "data" / "lfw_feats.npy"
OUT_CSV = BASE / "data" / "eval_one_user.csv"


def embed_folder(detector, recognizer, folder):
    items = []   # (tên đợt chụp, vector)
    for p in sorted(folder.glob("*.jpg")):
        img = cv2.imread(str(p))
        feat = None if img is None else embed(detector, recognizer, img)
        if feat is None:
            print("Bo qua:", p.name)
            continue
        items.append((p.name.split("_")[0], feat))
    return items


def stats(label, arr):
    arr = np.asarray(arr)
    print(f"{label}: n={len(arr)}  trung binh={arr.mean():.3f}  "
          f"nho nhat={arr.min():.3f}  lon nhat={arr.max():.3f}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("name", help="ten thu muc nguoi dung trong data/enroll")
    ap.add_argument("--enroll-session", default="sang",
                    help="dot chup dung de DANG KY; cac dot con lai dung de KIEM TRA")
    args = ap.parse_args()

    person_dir = ENROLL_DIR / args.name
    if not person_dir.exists():
        raise SystemExit(f"Khong co thu muc {person_dir}")
    if not LFW_FEATS.exists():
        raise SystemExit("Chua co lfw_feats.npy. Hay chay build_lfw_feats.py truoc.")

    detector, recognizer = load_models()
    items = embed_folder(detector, recognizer, person_dir)
    sessions = sorted({s for s, _ in items})
    print("Cac dot chup tim thay:", sessions)

    enroll = np.stack([f for s, f in items if s == args.enroll_session]) \
        if any(s == args.enroll_session for s, _ in items) else None
    if enroll is None:
        raise SystemExit(f"Khong co anh cua dot '{args.enroll_session}'. "
                         f"Hay chon mot trong: {sessions}")
    probes = np.stack([f for s, f in items if s != args.enroll_session]) \
        if any(s != args.enroll_session for s, _ in items) else None
    if probes is None:
        raise SystemExit("Chi co 1 dot chup. Hay thu them it nhat 1 dot khac dieu kien anh sang.")

    template = enroll.mean(axis=0)               # mẫu đăng ký = trung bình các vector
    template /= np.linalg.norm(template)

    genuine = probes @ template                  # cùng người, đợt chụp khác
    lfw = np.load(LFW_FEATS)
    impostor = lfw @ template                    # người lạ từ LFW

    print(f"\nDang ky bang {len(enroll)} anh (dot '{args.enroll_session}'), "
          f"kiem tra bang {len(probes)} anh cua dot khac, {len(lfw)} nguoi la.\n")
    stats("Cung nguoi (khac dot chup)", genuine)
    stats("Nguoi la (LFW)            ", impostor)

    # Thêm những người khác trong data/enroll (nếu có) làm người lạ bổ sung
    local = []
    for other in sorted(p for p in ENROLL_DIR.iterdir() if p.is_dir() and p.name != args.name):
        local += [float(f @ template) for _, f in embed_folder(detector, recognizer, other)]
    if local:
        stats("Nguoi la (ban be chup)    ", local)

    ts = np.arange(0.0, 1.0, 0.005)
    rows = [(t, float((impostor >= t).mean()), float((genuine < t).mean())) for t in ts]
    with open(OUT_CSV, "w", encoding="utf-8") as f:
        f.write("threshold,FAR,FRR\n")
        for t, far, frr in rows:
            f.write(f"{t:.3f},{far:.5f},{frr:.5f}\n")

    print("\nNguong | FAR      | FRR")
    for t in (0.30, 0.363, 0.40, 0.45, 0.50, 0.55, 0.60):
        print(f"{t:.3f}  | {(impostor >= t).mean():7.2%}  | {(genuine < t).mean():6.1%}")

    for target in (0.01, 0.001):
        t = next((t for t, far, _ in rows if far <= target), None)
        if t is not None:
            frr = float((genuine < t).mean())
            print(f"\nNguong nho nhat dat FAR <= {target:.1%}: {t:.3f}  ->  FRR = {frr:.1%}")

    print(f"\nDiem thap nhat cua nguoi dung that: {genuine.min():.3f}")
    print(f"Diem cao nhat cua nguoi la LFW   : {impostor.max():.3f}")
    if len(probes) < 20:
        print("\nLUU Y: chi co", len(probes), "anh kiem tra, FRR chua on dinh. Nen thu them dot chup.")


if __name__ == "__main__":
    main()