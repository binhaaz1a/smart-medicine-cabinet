> Bản Flutter Web hiện tại dùng Python và Firestore. Xem [hướng dẫn bàn giao](../README.md) trước. Nội dung dưới đây mô tả các phiên bản cũ.

# Tủ thuốc gia đình

Bản Web dùng Firestore và Web Push qua laptop. Mỗi mã tủ đại diện cho một người. Không dùng chung một mã cho hai người vì bản tin sinh hiệu chưa có mã người đo.

## Chuyển sang bản gia đình

1. Mở Firestore → users → tài liệu UID của người chăm sóc. Giữ cabinetId cũ. Thêm cabinetIds (array gồm các chuỗi mã tủ được xem), editableCabinetIds (array con được sửa lịch) và profiles (map có khóa là mã tủ, giá trị là tên hiển thị). Ví dụ cabinetIds = ["cabinet01"], editableCabinetIds = ["cabinet01"], profiles = {"cabinet01":"Ba"}. Chỉ cấp quyền cho đúng UID.
2. Chạy từ thư mục smart-medicine-cabinet nếu chưa triển khai bản mới.

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\publish_monitor.ps1

3. Dừng gateway --monitor-only cũ bằng Ctrl+C. Giữ Mosquitto đang chạy. Mở software/start_family.bat. Chỉ chạy một gateway cho mỗi tủ. Không sửa lịch đồng thời trên dashboard cũ. Lịch đã có trên Firestore là lịch ban đầu. Chế độ gia đình không nhập lịch từ dashboard cũ.
4. Với tủ mới, tạo cabinets/cabinet02 gồm items dạng array rỗng và online dạng boolean false. Cấp quyền và thêm tên vào profiles. Cấu hình thiết bị gửi đúng medcab/cabinet02/... và chạy .\software\start_family.bat cabinet02 trong cửa sổ mới. Dịch vụ nhận diện cũng cần được cấu hình theo từng thiết bị nếu dùng xác thực.
5. Mở URL Hosting bằng Safari trên iOS 16.4 trở lên, Chia sẻ → Thêm vào Màn hình chính. Mở từ biểu tượng, đăng nhập, nhấn chuông → Bật thông báo trên iPhone → Cho phép. Một tài khoản lưu một đăng ký thông báo. Sau khi đăng xuất cần bật lại. Không chia sẻ khóa webpush.pem và serviceAccountKey.json.
6. Từ Lịch, chọn Chỉnh lịch. Dùng đúng mã ngăn do firmware quy định và tên không dấu. Lịch có 1–3 ngăn. Yêu cầu quá 15 phút sẽ bị từ chối khi gateway kết nối lại. MQTT đã nhận chỉ là xác nhận của broker. Kiểm tra trực tiếp trên tủ trước khi dựa vào lịch mới.
7. Cảnh báo gồm bỏ lỡ, hết thời gian xác thực, nút dự phòng và bản tin offline mới. Nếu laptop hoặc broker ngừng chạy, gateway không gửi được thông báo. Email của bridge.py cũ hoạt động riêng nếu bạn chạy nó với SMTP đã cấu hình.
