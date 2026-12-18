> Bản Flutter Web hiện tại dùng Python và Firestore. Xem [hướng dẫn bàn giao](../README.md) trước. Nội dung dưới đây mô tả các phiên bản cũ.

# Ứng dụng tủ thuốc thông minh

## Mở trên iPhone qua Wi-Fi

Kết nối iPhone và laptop vào cùng mạng riêng. Nhấp đúp `start_iphone.bat` trên Windows, giữ cửa sổ mở và quét `iphone-qr.png` bằng Camera hoặc nhập địa chỉ hiện trong cửa sổ vào Safari. Nếu địa chỉ thay đổi, quét lại mã mới. Dừng bằng Ctrl+C hoặc `stop_iphone.bat`.

Trong Safari chọn Chia sẻ → Thêm vào Màn hình chính → Mở dưới dạng ứng dụng web (nếu có) → Thêm. Bản minh họa lưu thay đổi trong phiên, làm mới trang sẽ đặt lại. Máy chủ chỉ phục vụ thư mục build/web. Bản này chưa kết nối Firebase hay thông báo đẩy trên Web.

Để biên dịch lại từ thư mục app, chạy `C:\dev\flutter-sdk\bin\flutter.bat build web --release --no-web-resources-cdn`.

Ứng dụng Flutter cho người thân theo dõi tủ qua Internet. Giao diện gồm tổng quan, lịch, nhật ký và sinh hiệu. Xác thực khuôn mặt chạy trên laptop bằng `software/face_service.py`. Ứng dụng điện thoại dùng Firebase Authentication để đăng nhập người thân.

## Mở bản minh họa

Từ thư mục này, chạy `flutter pub get` và `flutter run`. Khi chưa truyền cấu hình Firebase, ứng dụng mở dữ liệu mẫu có nhãn minh họa. Có thể chỉnh lịch trong phiên minh họa.

## Kết nối thật

1. Tạo Firebase project, bật Authentication với Email/Password, tạo Cloud Firestore và đăng ký Android có package `vn.smartcabinet.medicine_cabinet_app`.
2. Trong Firebase Console lấy các giá trị Android API key, App ID, Project ID và Messaging sender ID. Truyền vào lệnh Flutter theo mẫu PowerShell sau, thay các giá trị bằng cấu hình của bạn.

```powershell
flutter run --dart-define=FIREBASE_API_KEY=... --dart-define=FIREBASE_APP_ID=... --dart-define=FIREBASE_PROJECT_ID=... --dart-define=FIREBASE_SENDER_ID=...
```

3. Làm theo `../cloud/README.md` để triển khai Functions, rules, cấp mã ghép tủ và chạy gateway trên laptop.
4. Đăng ký tài khoản trong ứng dụng, nhập mã ghép tủ do quản trị viên tạo. Kết nối Internet để nhận dữ liệu.
5. Để tạo APK minh họa, chạy `flutter build apk --debug`. APK có Firebase cần thêm bốn tham số `--dart-define` như trên.

Ứng dụng cần xác nhận lịch đã được thiết bị nhận trước khi sử dụng thực tế. Sinh hiệu chỉ phục vụ tham khảo.
