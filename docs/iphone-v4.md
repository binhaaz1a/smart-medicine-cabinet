# Tủ thuốc gia đình trên iPhone

Mở https://smart-medicine-cabinet-eaca1.web.app từ Safari hoặc biểu tượng đã thêm vào Màn hình chính. Trên Windows, sau khi khởi động máy, mở Mosquitto và chạy software/start_family.bat một lần. Không chạy cùng gateway --monitor-only.

## Thử trên hồ sơ mô phỏng

Chạm tên người thân → chọn demo02 → Tổng quan → Trình diễn một lượt cấp. Chọn một giờ đã qua trong ngày, thử Đã cấp hoặc Bỏ lỡ, rồi Đặt lại. Các thao tác trình diễn chỉ lưu trong phiên. Chỉnh lịch mô phỏng vẫn lưu vào Firestore của demo02.

Thông tin hồ sơ tùy chỉnh, ảnh đại diện, dấu đã đọc và lượng thuốc nhập tay nằm trong trình duyệt trên máy này. Số lượng không tự giảm khi nhận bản tin cấp thuốc.

Trong Nhật ký, lọc theo tên, ngày, cảnh báo hoặc xác thực. Chạm một dòng để xem giờ hẹn và mã lượt. Trong Nhật ký và Sinh hiệu, chọn Tải CSV hoặc In / PDF. Trên iPhone, mở bản xem trước khi in, dùng Chia sẻ rồi Lưu vào Tệp. Báo cáo lấy các dòng đang lọc từ tối đa 500 bản ghi mới nhất mỗi loại.

## Giao thức cần tích hợp với firmware

- ESP32 gửi medcab/cabinet01/status định kỳ, ví dụ mỗi 60 giây, với online dạng boolean và ts tính bằng giây Unix UTC. Sau 5 phút thiếu cập nhật, trạng thái trực tuyến được đánh dấu cần cập nhật.
- Khi đến lịch, gửi due với event_id, slot, med, due_ts. Gửi event cùng event_id, type là dispensed hoặc missed, ts và method nếu có. Giữ nguyên giờ hẹn ban đầu qua các lần nhắc. Tiến độ dùng ngăn và giờ hẹn trong lịch hiện tại. Lịch sửa giữa ngày có thể không khớp bản ghi cũ. Đã cấp không xác nhận đã uống.
- Gateway phát medcab/cabinet01/cmd/schedule theo phiên bản, chỉ gồm các ngăn đang bật. Firmware phải chọn ngăn theo slot, không dùng thứ tự mảng. Tên được chuyển sang không dấu cho LCD. Lưu ít nhất một ngăn bật.
- Sau khi lưu và áp dụng lịch thành công, thiết bị phát medcab/cabinet01/ack/schedule với {"version":123,"applied":true}, QoS 1, không retain. Thay 123 bằng phiên bản vừa nhận. Nếu thất bại gửi applied=false. Chỉ xác nhận khi thiết bị thực sự áp dụng lịch. Không giả lập phản hồi trên tủ thật.
