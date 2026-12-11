import random
from pathlib import Path

import cv2
import numpy as np

from face_utils import load_models, embed

BASE = Path(__file__).parent
LFW_DIR = BASE / "data" / "lfwfunneled"
OUT = BASE / "data" / "lfw_feats.npy"
MAX_PEOPLE = 2000   # mỗi người lấy 1 ảnh


def main():
    if not LFW_DIR.exists():
        raise SystemExit("Chua co data/lfw. Hay tai va giai nen lfw.tgz truoc.")

    person_dirs = sorted({p.parent for p in LFW_DIR.rglob("*.jpg")})
    random.Random(0).shuffle(person_dirs)           # xáo trộn cố định để kết quả lặp lại được
    person_dirs = person_dirs[:MAX_PEOPLE]
    print(f"Tim thay {len(person_dirs)} nguoi (da gioi han {MAX_PEOPLE}).")

    detector, recognizer = load_models()
    feats, skipped = [], 0
    for i, d in enumerate(person_dirs, 1):
        img_path = sorted(d.glob("*.jpg"))[0]
        img = cv2.imread(str(img_path))
        feat = None if img is None else embed(detector, recognizer, img)
        if feat is None:
            skipped += 1
        else:
            feats.append(feat)
        if i % 200 == 0:
            print(f"  {i}/{len(person_dirs)}")

    np.save(OUT, np.stack(feats))
    print(f"Xong: {len(feats)} vector, bo qua {skipped} anh. Da luu {OUT}")


if __name__ == "__main__":
    main()