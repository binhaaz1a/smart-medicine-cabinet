import cv2

cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)  # CAP_DSHOW giúp mở webcam ổn định hơn trên Windows
if not cap.isOpened():
    raise SystemExit("Không mở được webcam")

while True:
    ok, frame = cap.read()
    if not ok:
        break
    cv2.imshow("cam", frame)
    if cv2.waitKey(1) & 0xFF == ord("q"):
        break

cap.release()
cv2.destroyAllWindows()