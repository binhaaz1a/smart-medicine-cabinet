# API giao tiếp - Tủ thuốc thông minh

## Quy ước chung
- Broker: <IP laptop>:1883, user: medcab (mật khẩu trao đổi riêng, KHÔNG ghi vào file này)
- Tiền tố topic: medcab/<device_id>/ ; device_id = cabinet01
- Mọi tin nhắn là JSON, mã hóa UTF-8
- ts = Unix timestamp UTC (giây). Chỉ đổi sang giờ Việt Nam khi hiển thị
- QoS 1 cho due, auth, event, cmd; QoS 0 cho vitals

## Topic ESP32 -> Laptop
| Topic | Nội dung | Ghi chú |
|---|---|---|
| status | {"online":true} | retained; online:false đặt bằng Last Will |
| due | {"event_id","slot","med","due_ts","window_min"} | tới giờ uống thuốc |
| event | {"event_id","type","ts"} | type: dispensed, missed, auth_timeout, button_override |
| vitals | {"ts","hr","spo2","valid"} | valid=false nếu đo không ổn định |

## Topic Laptop -> ESP32
| Topic | Nội dung | Ghi chú |
|---|---|---|
| auth | {"event_id","result","score","ts"} | result: ok hoặc fail; ESP32 chỉ chấp nhận khi đang chờ đúng event_id |
| cmd/schedule | {"version","items":[{"slot","time","days","med"}]} | retained; ESP32 lưu vào NVS |

## Tham số thời gian (cần chốt)
- Thời gian chờ xác thực khuôn mặt: ___ giây
- Cửa sổ cấp thuốc (từ giờ hẹn): ___ phút
- Số lần nhắc lại và khoảng cách: ___
- Thời gian đo nhịp tim/SpO2: ___ giây

## Quy tắc xử lý
- Mỗi event_id chỉ cấp thuốc tối đa 1 lần
- Hết cửa sổ cấp thuốc: ghi event "missed", khóa ngăn
- Mất kết nối: ESP32 lưu sự kiện vào hàng đợi cục bộ, gửi bù khi có mạng lại

## Xác thực
- auth có thêm: reason ("", timeout, camera) và user.
- due có thêm trường tùy chọn auth_timeout_s (nếu không có thì mặc định 30 giây).
- Topic mới medcab/<device_id>/svc/status (retained): {"online": true/false}, cho biết dịch vụ nhận diện còn chạy hay không. Firmware nên kiểm tra topic này để biết khi nào chuyển sang chế độ nút bấm dự phòng.
- Bảng tham số: ngưỡng 0.40, quy tắc 3/5 khung hình, thời gian chờ mặc định 30 giây.
- docs/api.md: reason nhận các giá trị "", no_face, timeout, camera.
## cmd/schedule
{"version": 1796999999, "items": [{"slot":"sang","time":"08:00","days":"1234567","med":"Thuoc A"}]}
## Xác nhận lịch
Chỉ gửi ack/schedule sau khi lưu và áp dụng version, QoS 1, không retain.
Ví dụ {"version":1796999999,"applied":true}. Khi thất bại gửi false. Không suy ra ngăn từ vị trí mảng.
Gửi status có online và ts (giây UTC) mỗi 60 giây. Dùng ID riêng cho từng tủ.
