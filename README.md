# Tủ thuốc thông minh • Bàn giao 18/12/2026

Bản hiện hành gồm Flutter Web cho iPhone, Firebase Authentication, Firestore, Hosting và các dịch vụ Python chạy trên Windows. Mosquitto nối laptop với ESP32-S3. Các tài liệu v2, mẫu Cloud Functions và APK cũ chỉ để tham khảo. Hướng dẫn này được ưu tiên khi có khác biệt.

## Cài đặt trong dự án thử riêng

1. Mở PowerShell ở thư mục dự án. Cài Python 3.11, Mosquitto, Flutter tương thích pubspec.yaml và Firebase CLI. Tạo tài khoản broker riêng trong mạng thử. Không đưa broker hoặc dashboard ra Internet.

~~~powershell
Set-Location software
py -3.11 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
New-Item -ItemType Directory -Force data
.\.venv\Scripts\python.exe test_membership.py
.\.venv\Scripts\python.exe test_devices.py
~~~

2. Điền MQTT_HOST, MQTT_PORT, MQTT_USER, MQTT_PASS, DEVICE_ID và DASH_PASS trong .env. Đặt tệp tài khoản dịch vụ thử ngoài repo và điền đường dẫn tuyệt đối vào GOOGLE_APPLICATION_CREDENTIALS. Chỉ cấp quyền cần thiết để dịch vụ tra cứu tài khoản Auth và quản lý dữ liệu Firestore. Ba trường SMTP có thể để trống. Không gửi .env, khóa, ảnh khuôn mặt, mẫu nhận diện hay mã kích hoạt.
3. Tạo ứng dụng Web trong dự án Firebase thử. Bật Email/Password và tạo Firestore ở chế độ hạn chế. Trong app, sao chép firebase.web.example.json thành firebase.web.json, điền năm giá trị từ cấu hình Web, giữ MONITOR_ONLY bằng true. Không đưa khóa quản trị vào Flutter. Luồng hiện tại dùng Firestore và Python, không cần triển khai Functions cũ.
4. Nếu dùng Web Push, từ software chạy .\.venv\Scripts\python.exe tao_vapid.py một lần. Điền đường dẫn PEM vào VAPID_PRIVATE_KEY và URL Hosting thử vào VAPID_SUBJECT. Thay chuỗi Base64 trong atob của app/web/push.js bằng khóa công khai vừa tạo. Trên iPhone thêm web vào Màn hình chính, mở từ biểu tượng và bật chuông.
5. Chạy từ thư mục gốc trong cửa sổ PowerShell mới. Thay PROJECT_ID bằng ID dự án thử. Chỉ triển khai sau khi kiểm tra ID, quyền và bản build.

~~~powershell
firebase login
Set-Location app
flutter pub get
flutter build web --release --no-web-resources-cdn --output=build/monitor --dart-define-from-file=firebase.web.json
Set-Location ..
firebase deploy --config firebase.monitor.json --project PROJECT_ID --only "firestore:rules,hosting"
~~~

## Chạy thử

- Từ software chạy .\start_family.bat một lần khi Mosquitto đã mở. Giữ cửa sổ dịch vụ thành viên và gateway hoạt động. Để thử riêng quản lý thành viên trên dự án trống, chỉ cần chạy .\.venv\Scripts\python.exe membership.py. Không chạy trùng dịch vụ.
- Đăng ký, mở liên kết xác minh, quay lại ứng dụng và chọn Tôi đã xác minh. Tạo tủ mô phỏng riêng rồi kích hoạt. Tài khoản có tủ sẵn vào dấu ba chấm → Thiết bị và quyền sở hữu. Không chạy init_membership.py khi cài mới. Đây là công cụ chuyển đổi một lần dành cho dữ liệu cũ, cần MIGRATION_PROJECT_ID và MIGRATION_OWNER_UID.
- Mời tài khoản đã xác minh bằng đúng email. Mã 6 số dùng một lần trong 10 phút, khóa sau 5 lần sai. Kiểm tra khi chưa duyệt, sau khi duyệt, khi cấp quyền sửa và sau khi thu hồi. Chuyển chủ chỉ cho thành viên đáng tin cậy. Chủ cũ còn quyền xem. Không thử hủy liên kết trên tủ thật.
- [Kích hoạt thiết bị](docs/ket-noi-tu-moi.md) dùng tem MEDDEVICE và mã 16 ký tự riêng. Không dùng lại ID đã cấp. [Giao thức MQTT](docs/api.md) mô tả bản tin giữa laptop và firmware. Cấu hình đúng ID riêng cho từng dịch vụ.
- Để thử webcam, tải hai mô hình theo software/models/README.txt. Chạy lần lượt enroll.py demo --session sang, face_service.py --enroll demo rồi face_service.py --once bằng Python trong .venv. Đóng tác vụ thử trước khi chạy start_all.bat. Dashboard cũ có thể nghe trên mọi giao diện mạng, chỉ dùng trong mạng thử được kiểm soát.

## Trạng thái và phần còn lại

Đã thử bằng tài khoản tạm trên Firebase với tủ mô phỏng riêng, gồm xác minh qua mã hành động, kích hoạt, mời, duyệt, đổi vai trò, lịch mô phỏng, khôi phục, chuyển chủ và hủy liên kết. Cần kiểm tra camera iPhone, thư đến thực tế và thiết bị vật lý. Thư mục firmware và hardware hiện chỉ có tài liệu giữ chỗ. Chưa xác nhận quy trình cấp thuốc trên tủ thật. Đã cấp không xác nhận đã uống. Số đo chỉ để tham khảo.
