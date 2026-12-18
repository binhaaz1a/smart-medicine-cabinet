> Bản Flutter Web hiện tại dùng Python và Firestore. Xem [hướng dẫn bàn giao](../README.md) trước. Nội dung dưới đây mô tả các phiên bản cũ.

# Đồng bộ đám mây

Luồng dự kiến gồm ESP32 ↔ MQTT ↔ gateway Python ↔ Firestore ↔ ứng dụng Flutter. Dịch vụ nhận diện vẫn chạy trên laptop. Gateway cần laptop và broker hoạt động để đồng bộ.

## Thiết lập

1. Tạo Firebase project, bật Email/Password Authentication và tạo Firestore. Cloud Functions và dịch vụ liên quan có thể yêu cầu gói Blaze và phát sinh chi phí.
2. Cài Node.js 22 và Firebase CLI. Trong thư mục `cloud`, chạy `firebase login`, sau đó `firebase use --add` và chọn project của bạn.
3. Vào `functions`, chạy `npm install`. Trở lại `cloud`, chạy `firebase deploy --only firestore:rules,functions` sau khi xem cấu hình dự án và chi phí.
4. Trên laptop, cấu hình thông tin xác thực tài khoản dịch vụ qua biến `GOOGLE_APPLICATION_CREDENTIALS` trỏ đến tệp JSON nằm ngoài repo. Đặt `GCLOUD_PROJECT` bằng Project ID. Trong `cloud/functions` chạy `node provision.js cabinet01` để tạo mã ghép dùng một lần, hết hạn sau một giờ.
5. Trong `software`, cài gói bằng `.venv\Scripts\python -m pip install -r requirements-cloud.txt`, đặt biến `GOOGLE_APPLICATION_CREDENTIALS` trong cùng terminal rồi chạy `.venv\Scripts\python cloud_sync.py`. Cấu hình MQTT trong `.env` như bridge hiện tại.
6. Đăng nhập ứng dụng và nhập mã ghép tủ. Thử thông điệp MQTT mô phỏng theo `docs/api.md` trước khi kết nối thiết bị thật.

## Dữ liệu

`cabinets/{id}` chứa trạng thái và lịch. Các collection con `events` và `vitals` lưu nhật ký. `commands` chứa lệnh lịch chờ gateway phát qua MQTT. Trạng thái published xác nhận broker nhận bản tin, chưa xác nhận firmware áp dụng.

Functions kiểm tra tài khoản và quyền ghép trước khi đọc hoặc sửa lịch. Chỉ gateway tin cậy dùng tài khoản dịch vụ để ghi dữ liệu. Không đưa khóa JSON vào Git. Thông báo đẩy cần FCM được cấu hình và thiết bị có quyền nhận. Gateway hiện xử lý bản tin trực tiếp trong RAM, cần bổ sung hàng đợi bền vững và xác nhận firmware trước khi triển khai lâu dài.
