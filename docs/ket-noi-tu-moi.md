# Kết nối tủ mới

## Trước khi thử
Cần triển khai đồng bộ Hosting, cloud/firestore.rules và dịch vụ software/membership.py. Trên laptop dự án, chạy software/start_family.bat để mở dịch vụ thành viên và gateway chính. Cài requirements-cloud.txt trong môi trường Python nếu chuyển máy. Dịch vụ thành viên chỉ chạy một bản. ESP32 chưa cần kết nối để thử tủ mô phỏng.

## Tài khoản mới
1. Đăng ký, mở liên kết xác minh và quay lại ứng dụng.
2. Dùng “Tạo tủ mô phỏng riêng” → “Tạo thiết bị thử” → “Kích hoạt và làm chủ tủ”. Mã thử chỉ dùng trong 10 phút bởi chính tài khoản tạo mã. Tủ mới có hai lịch mẫu và không phát lệnh MQTT.
3. Hoặc chọn “Thêm tủ của tôi”, quét tem MEDDEVICE hoặc nhập ID và nhập mã kích hoạt riêng.
4. Người thân dùng mã mời 6 chữ số do chủ tủ tạo. Chủ tủ phải duyệt yêu cầu.

## Tài khoản đã có tủ
Chọn dấu ba chấm → Thiết bị và quyền sở hữu để thêm tủ mới. Chạm tên người thân ở đầu trang để chuyển tủ. Chọn Quản lý thành viên → dấu ba chấm cạnh thành viên → Chuyển quyền sở hữu. Chủ cũ trở thành người chỉ xem. Muốn ngừng theo dõi, chọn Hủy liên kết.

## Cấp tem cho phần cứng mới trên laptop quản trị
Chỉ dùng ID mới chưa từng sử dụng. Ví dụ dưới đây dùng cabinet03. Thực hiện trước khi chạy gateway hoặc gửi dữ liệu cho ID đó.

    Set-Location .\software
    .\provision_device.bat cabinet03

Lệnh tạo hồ sơ thiết bị trên Firebase và tem data/activation/cabinet03.svg. Mã bí mật 16 ký tự chỉ hiện một lần trên terminal. Lưu riêng và trao trực tiếp cho chủ tủ. Không in mã này trên tem công khai. Không cần nút nhấn hay LCD. Việc kích hoạt xác nhận người có mã, không xác nhận tủ đã trực tuyến.

Sau khi kích hoạt, cấu hình firmware và tài khoản broker riêng theo ID. Ví dụ dùng tiền tố medcab/cabinet03/ và chạy gateway thêm trong cửa sổ riêng.

    .\start_family.bat cabinet03

Kiểm tra status, giờ cập nhật và ACK theo version. Không dùng chung dịch vụ nhận diện của tủ khác. Việc thay đổi quyền sở hữu không cấu hình Wi-Fi hay nạp firmware.

## Giới hạn
- Khôi phục đặt lại hồ sơ và ảnh trên trình duyệt này. Tủ sim_ riêng được đưa về lịch mẫu. Không xóa nhật ký, cấu hình ESP32, lịch tủ thật hoặc lịch demo02 dùng chung.
- Hủy liên kết khi còn thành viên khác yêu cầu chuyển quyền hoặc gỡ thành viên trước. Hủy tủ cuối cùng lưu trữ hồ sơ. Chưa có chức năng tái cấp mã cho tủ đã lưu trữ. ESP32 có thể vẫn chạy lịch trong bộ nhớ.
- Không dùng tủ đang vận hành để thử chuyển quyền hoặc lưu trữ. Chọn tủ sim_ mới.
