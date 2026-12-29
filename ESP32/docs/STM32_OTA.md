# Cập nhật STM32 qua CAN (UDS)

## Phần cứng
| ESP32 | Nối tới |
|---|---|
| GPIO17 (TWAI TX) / GPIO16 (TWAI RX) | CTX / CRX module SN65HVD230 (3V3) |
| GPIO26 | IN module relay cấp nguồn 3 STM32 (`lib/Config/src/Gw_Cfg.h`) |

STM32: PB9 TX / PB8 RX. 120 Ω chỉ ở 2 đầu bus (CANH–CANL ≈ 60 Ω khi tắt nguồn). **Không cần dây NRST.**

## File
Chỉ `ota_mcuN_vX.Y.Z.bin` từ `make` của Auto_STM32 (`make all-ecus VERSION=1.0.1`). ESP32 kiểm tra magic, CRC header,
ECU ID, kích thước ≤ 44 KB, CRC32 app, vector table **trước khi** gửi frame nào. Trên Supabase nên đặt version `mcu1-1.0.1`.

## Trình tự (`lib/Cdd/src/DiagTester_OtaFlasher.cpp`)
22 F1A0 → (App) 10 03, 10 02, chờ 1 s → 22 F1A0 = bootloader → 31 01 FF00 (7F 78 tới 5.5 s) → 34 00 44 08004400 size
→ 36 BSC 256 B × N (lặp block tối đa 2 lần nếu mất phản hồi) → 37 → 31 01 FF01 = 00 → 11 01, chờ 1.5 s
→ 22 F1A0 = App, 22 F189 = version của file. Chỉ báo thành công khi version khớp. OTA 24 KB ≈ 11 s.

Điều kiện: CAN OK, xe STOPPED, relay ON, không có OTA khác. Lỗi giữa chừng → ECU nằm bootloader, bấm cập nhật lại.

---

## Phase 9 – cập nhật do người dùng quyết định + khôi phục bản cũ (ĐÃ LÀM)

Code: `lib/Swc/src/Swc_UpdateManager.cpp` (task "swc-upd"), chính sách `lib/Swc/src/Update_Logic.cpp`,
sao lưu `lib/Cdd/src/DiagTester_Backup.cpp`, ép vào bootloader `DiagTester_OtaFlasher.cpp`. Hằng số: `Gw_Cfg.h` (`GW_UPD_*`).
Đường dẫn manual ở mục 3–4 (web dashboard → `/api/stm32/update`) **vẫn giữ** cho kỹ thuật viên, nhưng không có rollback.

### A. Supabase → ESP32 → người dùng
1. Bảng `bin_files` có cột `ecu` (1..3), `version` (`x.y.z`), `hidden` (`../../WEBSITE/supabase_phase9.sql`).
   Dòng cũ không có `ecu`: ESP32 đọc từ tên file `ota_mcuN_vX.Y.Z.bin`. `flag` **không còn** làm ESP32 tự tải.
2. ESP32 đọc bảng mỗi **30 s**. Bản **mới nhất, không ẩn** của 1 ECU > bản đang chạy (frame status) → thông báo
   **"Có bản cập nhật MCUx vX.Y.Z"** (loại `update`, chưa đọc).
3. **Chấp nhận** → lưu NVS → tải về `/upd_mcuN.bin` + kiểm tra đầy đủ (header, CRC, vector, đúng ECU, đúng version) → "Đã tải xong".
   Lỗi → "Tải thất bại" + nút **Tải lại**. **Từ chối** → xóa file; **nhắc lại sau lần khởi động sau** (chỉ lưu RAM).
4. Bản mới hơn xuất hiện → thay đề xuất cũ. ECU đã chạy bản đó (vd nạp tay) → đề xuất tự biến mất.

### B. Firmware lưu cho lần cập nhật sau
- ESP32 không đọc ngược firmware đang chạy trước khi cập nhật. Khi người dùng chấp nhận, ESP32 chỉ tải `/upd_mcuN.bin` và kiểm tra header, CRC, vector table, ECU ID, version.
- Cập nhật thành công và chạy thử đủ 10 giây → file cập nhật được đổi thành `/bk_mcuN.bin`, là bản firmware dự phòng cho **lần cập nhật sau**.
- Lần cập nhật đầu tiên khi chưa có `/bk_mcuN.bin` không có rollback. Nếu STM32 bị xóa/nạp lỗi, kết quả là `service`; kỹ thuật viên phải nạp lại bằng ST-Link.

### C. Menu ổ khóa và chuỗi cập nhật
| Xe đang chạy | Xe đang tắt |
|---|---|
| Khóa / Mở cửa · Tắt máy · Cập nhật và tắt máy* · Cập nhật và khởi động lại* | Khởi động xe (+ 2 mục cập nhật*) |

\* chỉ khi có ít nhất 1 ECU: đã chấp nhận + đã tải xong. Pin **< 30 %** → mục hiện nhưng khóa, ghi "Pin yếu – không thể cập nhật".
Mục tắt máy / cập nhật hỏi **Có / Không**.

Chuỗi (`runSequence`): STOPPED, giữ relay → khóa kênh UDS → từng ECU theo thứ tự **MCU1 → MCU3 → MCU2** → `Update_Logic::updateEcu`
→ thông báo kết quả từng ECU → **tắt máy**: ngắt relay · **khởi động lại**: ghi NVS "khởi động xe sau boot", ngắt relay,
gửi `powerSeq.state = "restarting"` (app Qt tự khởi động lại), 2 s sau reset ESP32 → boot: relay bật, xe RUNNING.
Không hủy được giữa chừng; lệnh tắt nguồn khác bị hoãn; pin tụt dưới 30 % giữa chừng vẫn nạp tiếp.

### D. `Update_Logic::updateEcu`
| Tình huống | Xử lý | Kết quả |
|---|---|---|
| File cập nhật hỏng & không tải lại được | không đụng ECU | `notReady` |
| Lỗi **trước khi xóa flash** (ECU không vào bootloader, kể cả sau khi ngắt relay) | không thử lại | `kept` – bản cũ vẫn chạy |
| Lỗi **sau khi xóa** (truyền, ghi flash, CRC) | thử lại **2 lần**; trước mỗi lần kiểm lại file SPIFFS, hỏng → tải lại | thành công → `updated` |
| Nạp xong nhưng **App mới không chạy / sai version** | **không thử lại** cùng file | nếu có backup thì khôi phục; chưa có backup → `service`, nạp lại bằng ST-Link |
| Nạp xong → **chạy thử 10 s**: ECU phải online, đúng version, không mất frame > 1 s | không đạt → nếu có backup thì khôi phục; chưa có backup → `service` | |
| **Khôi phục** = nạp backup + chạy thử | OK | `restored` – "Đã khôi phục bản x.y.z" |
| Khôi phục cũng lỗi | cờ "đang cập nhật" giữ trong NVS | `service` – "MCUx cần bảo dưỡng" |

**ECU im lặng (App treo)**: `OtaFlasher` ngắt relay 300 ms, bật lại, gửi `10 02` mỗi ~15 ms trong 1.5 s → bootloader nhận trong
**boot window 100 ms** (`STM32/docs/10_BOOTLOADER_16KB.md`). Relay chung → **cả 3 ECU** khởi động lại (chấp nhận được khi tắt máy).

### E. Khởi động / mất điện giữa chừng
- 3 s sau boot và sau "Khởi động xe": ECU có cờ "đang cập nhật" hoặc không gửi frame → hỏi `22 F1A0`;
  đang ở bootloader → có `/bk_mcuN.bin` thì tự khôi phục (`recoverEcu`), không có backup thì thông báo "Cần bảo dưỡng" để kỹ thuật viên nạp lại bằng ST-Link.
- ESP32 mất điện giữa lúc nạp → cờ NVS → xử lý ở lần khởi động sau như trên. App Qt bị rút cáp → ESP32 vẫn làm tới hết.

### F. Kiểm chứng trên PC
- `STM32/Test_Host/cosim/cosim_update.cpp` (bootloader STM32 thật, thời gian xóa/ghi flash thật, App mô phỏng có ISO-TP):
  sao lưu 0x23 đúng từng byte, cập nhật OK, lỗi truyền 3 lần → khôi phục, lỗi 1 lần → lần 2 OK, file hỏng → tải lại,
  không Wi-Fi → khôi phục, App mới treo → bắt boot window → khôi phục, ECU rút dây → giữ bản cũ, App cũ treo → vẫn cập nhật được,
  flash hỏng → cần bảo dưỡng → phục hồi lúc khởi động. **28 case × 3 ECU**.
- `test/host/test_update_logic.cpp` 26 case (mọi nhánh). 10 lỗi cài cố ý (thứ tự, không thử lại, không promote, không ép boot,
  0x23 đọc vùng DTC, bỏ boot window, pin yếu không khóa, ...) → đều bị bắt.

### G. Hướng phát triển (ghi trong báo cáo)
- A/B 2 vùng App trên STM32 (không cần ESP32 giữ backup) nếu App ≤ ~22 KB.
- SecurityAccess 0x27 trước 0x23 / 0x34; ký số file OTA.
