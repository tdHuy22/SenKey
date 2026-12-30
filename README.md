<div align="center">

# 🇻🇳 SenKey

**Bộ gõ tiếng Việt cho macOS: nhẹ, ổn định, không lặp chữ**

Telex · VNI · Simple Telex · VIQR · gõ tắt · kiểu gõ riêng cho từng ứng dụng · không gạch chân (marked text)

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)
![Swift 5](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)
![Universal](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-4B8BBE)
![Tests](https://img.shields.io/badge/tests-497%2F497%20passing-2ea44f)
![Speed](https://img.shields.io/badge/engine-~1.2%C2%B5s%2Fph%C3%ADm-orange)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Cài đặt](#-cài-đặt) · [Sử dụng](#-sử-dụng) · [Cách hoạt động](#-vì-sao-ổn-định-hơn) · [Gỡ cài đặt](#️-gỡ-cài-đặt) · [Donate](#-nạp-token-cho-tác-giả)

</div>

---

## ✨ Tính năng

|  |  |
|---|---|
| ⌨️ **Telex, VNI, Simple Telex, VIQR** | Đặt dấu kiểu mới (`hoà`) hoặc kiểu cũ (`hòa`), kiểm tra âm tiết hợp lệ |
| ✂️ **Gõ tắt** | `ko` → `không`, `Ko` → `Không`, `KO` → `KHÔNG`; chèn ngày giờ bằng `{date}`, `{time}`; dùng được cả khi gõ tiếng Anh |
| ⚡ **Gõ nhanh** | Quick Telex (`cc` → `ch`, `nn` → `ng`…), phụ âm đầu/cuối gõ tắt (`f` → `ph`, `g` → `ng`…), tự viết hoa đầu câu. Tắt sẵn, bật trong Cài đặt |
| 🎯 **Riêng cho từng app** | VS Code gõ tiếng Anh, Messenger gõ Telex, Excel gõ VNI. SenKey tự nhớ |
| 🤖 **Agent CLI trong Terminal** | Gõ tiếng Việt trong `claude`, `opencode`, `codex`, `gemini`… mà dấu nhắc shell trong cùng Terminal vẫn tiếng Anh. Tắt sẵn, bật trong Cài đặt |
| 🚫 **Không marked text** | Không có chữ gạch chân, không lặp chữ kiểu `viêviệt` |
| 🌐 **Sửa lỗi ô gợi ý** | Thanh địa chỉ Chrome / Safari / Firefox / Edge / Arc / Cốc Cốc, Spotlight, Raycast, Alfred, Excel |
| 🔤 **Tự khôi phục tiếng Anh** | Từ điển 1.414 từ: `different`, `message`, `more`, `data` vẫn là chính nó. Từ trùng tiếng Việt (`this` → `thí`) thì nhấn **Esc** để lấy lại tiếng Anh |
| 🔔 **Tiếng máy đánh chữ** | Lách cách như máy Hermes thời xưa ở mọi phím, Enter có chuông "ting". Tắt sẵn, bật ở menu, chỉnh âm lượng trong Cài đặt |
| 🔄 **Tự cập nhật** | Mỗi ngày hỏi GitHub một lần, kiểm chữ ký trước khi cài. Tắt được |
| ⚡ **Siêu nhẹ** | Engine xử lý mỗi phím trong khoảng 1,2 µs, app nằm gọn trên menu bar |
| 🛡️ **An toàn** | Tự gỡ bộ bắt phím trong 0,5 giây khi mất quyền Trợ năng, không làm treo máy |

## 📦 Cài đặt

### ⚡ Cách nhanh nhất: dán một dòng lệnh (khuyên dùng)

1. Mở **Terminal**: nhấn **⌘ Command + Space**, gõ `Terminal`, nhấn **Enter**.
2. Chép dòng dưới đây, dán vào Terminal (**⌘ Command + V**) rồi nhấn **Enter**:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/tdHuy22/SenKey/main/get.sh | bash
   ```

3. Cửa sổ **Chào mừng đến với SenKey** hiện ra. Làm theo từng bước trong đó, bước nào xong sẽ có dấu ✓ xanh.

Cách này tự tải bản mới nhất, cài vào **Applications** và mở app. macOS không chặn gì cả.
**Muốn cập nhật:** chạy lại đúng dòng lệnh trên.

### 💿 Hoặc tải file cài đặt

1. Tải [**SenKey.dmg**](https://github.com/tdHuy22/SenKey/releases/latest/download/SenKey.dmg), mở file, kéo **SenKey** vào thư mục **Applications**.
2. Mở SenKey trong Applications. Lần đầu macOS sẽ báo *"không thể xác minh nhà phát triển"*, vì SenKey chưa trả phí để Apple công chứng:
   - Bấm **Xong**.
   - Vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, kéo xuống dưới cùng, bấm **Vẫn mở** (*Open Anyway*), nhập mật khẩu máy.
3. Cửa sổ hướng dẫn của SenKey hiện ra. Làm theo từng bước là xong.

### ✅ Cửa sổ hướng dẫn sẽ nhờ bạn

1. **Cho phép SenKey dùng bàn phím:** bấm **Mở Cài đặt**, bật công tắc cạnh **SenKey** trong danh sách **Trợ năng**.
2. **Không dùng cùng lúc bộ gõ khác:** nếu đang chọn tiếng Việt của Apple hoặc đang mở EVKey, UniKey… thì chuyển về **ABC** hoặc thoát app đó.
3. **Gõ thử** ngay trong cửa sổ. Thấy chữ **Vi** trên thanh menu (góc trên bên phải màn hình) là xong 🎉

Mở lại cửa sổ này bất cứ lúc nào: bấm **Vi/En** trên thanh menu → **Hướng dẫn cài đặt…**

### 🔏 Kiểm tra bản cài là thật

SenKey đọc được mọi phím bạn gõ, nên chỉ cài bản mang đúng chữ ký của tác giả. Lệnh cài một dòng ở trên tự kiểm việc này
và từ chối cài nếu chữ ký sai. Nếu cài từ file DMG, mở file DMG rồi kiểm **trước khi kéo vào Applications** (in ra `SenKey thật` là đúng; đã cài rồi thì thay đường dẫn bằng `/Applications/SenKey.app`):

```bash
codesign --verify --strict --deep -R '=identifier "vn.senkey.app" and certificate leaf = H"e90227565deafdcd07f260406f4934fe32ed72d6"' /Volumes/SenKey/SenKey.app && echo "SenKey thật"
```

> [!WARNING]
> **Đừng tắt quyền Trợ năng của SenKey khi app đang chạy.** Trên một số bản macOS, việc này có thể làm treo bàn phím và chuột.
> Muốn tắt quyền thì bấm **Vi/En → Thoát SenKey** trước.

<details>
<summary><b>🛠️ Dành cho lập trình viên: build từ mã nguồn</b></summary>

<br>

Chỉ cần Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/tdHuy22/SenKey.git
cd SenKey
./make-cert.sh   # chỉ cần chạy một lần: đặt passphrase cho chứng chỉ ký
./install.sh     # build, ký (hỏi passphrase), chép vào /Applications, mở app
```

`make-cert.sh` tạo chứng chỉ tự ký **"SenKey Dev"** trong một keychain riêng tại
`~/Library/Application Support/SenKey/signing/`. Nó không đụng vào keychain đăng nhập. Keychain này khoá bằng
**passphrase do bạn đặt**, không lưu ra file; cất passphrase vào trình quản lý mật khẩu.
`build.sh` hỏi passphrase mỗi lần ký và khoá keychain ngay sau đó, nên mọi bản build có **cùng chữ ký**. Nhờ vậy khi cập nhật
bằng `./install.sh`, bạn **không phải cấp lại quyền Trợ năng**. Không có chứng chỉ thì app được ký ad-hoc và mỗi lần cài phải cấp lại quyền.

Ai có khoá này thì ký được app giả mà macOS coi là SenKey, nên đừng để khoá ở dạng dễ đọc. Máy tạo chứng chỉ bằng bản cũ
của `make-cert.sh` (còn file `keychain-password`) thì chạy lại `./make-cert.sh` một lần để chuyển sang passphrase.

Đóng gói bản phát hành (`build/release/SenKey.zip` và `SenKey.dmg`): `./package.sh`. Script từ chối đóng gói nếu app không khớp
chữ ký ghim trong `get.sh`. Repo bật immutable releases, nên đăng bản nháp, kiểm xong rồi mới công bố: đã công bố thì không thay file được nữa.

</details>

## 🚀 Sử dụng

| Thao tác | Kết quả |
|---|---|
| Nhìn biểu tượng **Vi / En** trên menu bar | Trạng thái của ứng dụng đang dùng |
| Nhấn rồi thả **⌃⇧** (Control + Shift) | Đảo Việt/Anh cho *riêng app hiện tại*, app tự ghi nhớ |
| Menu → **Kiểu gõ cho ‹app›** | Theo mặc định · Telex · VNI · Tiếng Anh |
| Menu → **Cài đặt & danh sách ứng dụng…** | Bốn thẻ: Bộ gõ · Gõ tắt · Ứng dụng · Hệ thống |
| Nhấn **Esc** khi đang gõ dở | Từ trở về đúng phím đã gõ (`mĩ` → `mix`), phần còn lại của từ gõ nguyên phím |
| Nhấn rồi thả riêng **⌥ Option** | Như Esc nếu đang gõ dở; chưa gõ gì thì từ kế tiếp gõ nguyên phím. Đổi sang ⌃ hoặc tắt trong Cài đặt |
| Menu → **Báo lỗi…** | Mở trang báo lỗi, chép sẵn thông tin máy và nhật ký (không có phím bạn gõ) để dán vào |

Phím tắt đảo Việt/Anh có thể đổi sang **⌥Z**, **⌃Space**, **⌘⇧Space** hoặc tự ghi một tổ hợp bất kỳ trong **Cài đặt → Hệ thống**.
Ứng dụng nào gõ ra sai hoặc thiếu chữ thì bật **Từng phím** cho nó trong **Cài đặt → Ứng dụng**.
Trong Terminal, agent CLI (`claude`, `opencode`, `codex`, `gemini`, `aider`…) có luật riêng **Agent CLI trong Terminal**: đặt Terminal là Tiếng Anh, agent theo mặc định, thế là gõ tiếng Việt cho agent còn lệnh shell không bị thêm dấu. Nhấn ⌃⇧ khi đang ở agent thì chỉ đổi luật của agent. Tính năng này tắt sẵn, bật ở **Cài đặt → Ứng dụng**.
SenKey nhận ra agent bằng danh sách tiến trình trong các cửa sổ Terminal và tiêu đề cửa sổ đang mở (quyền Trợ năng sẵn có, không xin thêm quyền), không phân tích biến môi trường (bộ đệm chứa chúng được xoá ngay) và không ghi lại dòng lệnh.
Bật **Tiếng máy đánh chữ** ngay trên menu; âm lượng chỉnh ở **Cài đặt → Hệ thống → Tiếng gõ**. Phím tắt ⌘/⌃ và phím giữ lâu không kêu.
**Cài đặt → Hệ thống → Xuất cài đặt** lưu mọi thứ (cả gõ tắt) ra một file để chuyển sang máy khác.

**VIQR:** `a'` á · ``a` `` à · `a?` ả · `a~` ã · `a.` ạ · `a^` â · `a(` ă · `o+` ơ · `dd` đ. Muốn gõ dấu câu ngay sau chữ thì thêm `\` (`đi\.` → `đi.`).

## 🧠 Vì sao ổn định hơn

```mermaid
flowchart LR
    A[Phím bấm] --> B[SenKey]
    B --> C{Chữ có đổi?}
    C -- Không --> D[Giữ phím gốc]
    C -- Có --> E[Xoá 2, gõ ệt]
```

- **Không dùng marked text.** Mỗi phím chỉ gửi phần chênh lệch: `viet` + `j` → xoá 2 ký tự, gõ `ệt`.
  Nếu phím không làm thay đổi gì, phím gốc được giữ nguyên.
- **Ô gợi ý được xử lý riêng.** SenKey gõ trước một ký tự vô hình để huỷ phần gợi ý đang bôi đen rồi mới xoá.
  Bật/tắt được cho từng app.
- **Nhận đúng app đang nhận phím** qua Accessibility. Spotlight và Raycast không phải app ở phía trước, nhưng vẫn được nhận đúng.
- **Không sửa nhầm chỗ khác.** Từ đang gõ bị bỏ khi bạn click chuột, đổi app hoặc dùng ⌘ / ⌃ / ⌥.
- **Tự hồi phục.** Nếu macOS tắt event tap khi hệ thống quá tải, SenKey tự bật lại.

## ⚠️ Giới hạn

- Ô mật khẩu và **Secure Keyboard Entry** (Terminal, 1Password…) chặn mọi bộ gõ dạng này, nên gõ ra chữ không dấu.
- Lời hỏi mật khẩu trong Terminal (`sudo`, `ssh`) không phải ô mật khẩu thật, nên SenKey vẫn thêm dấu (`password` thành `pasword`).
  Chuyển sang **En** trước khi gõ mật khẩu ở đó, hoặc đặt Terminal ở chế độ tiếng Anh.
- Sau khi nhấn Space rồi Backspace quay lại từ trước, cần gõ lại cả từ để thêm dấu.
- Từ tiếng Anh trùng một từ Việt có thật (`this` → `thí`, `has` → `há`) giữ dạng tiếng Việt, vì Telex chỉ có đúng cách gõ đó. Nhấn **Esc** để lấy lại tiếng Anh.
- `ass` ra `as`, để gõ được tên lệnh như `as-start`. Muốn chữ `ass` thì gõ `asss`.
- Nhận agent CLI chỉ chạy trong **Terminal** của macOS (iTerm, Ghostty, Warp… dùng luật của app như cũ).
  Agent chạy trong `tmux`, `screen` hay qua `ssh` không nhận ra được; khi không chắc, SenKey coi là dấu nhắc shell.
  Vừa mở hay thoát agent, có thể mất tới khoảng 1 giây (sau Enter, ⌃C, ⌃D thì nhanh hơn) để biểu tượng Vi/En đổi theo.
  Vừa đổi tab thì 0,3 s đầu tạm coi là shell; lúc còn giữ chuột (kéo tab, nhấn giữ menu) cũng tạm coi là shell.
  Vừa click hay đổi tab lúc Terminal bận (agent in ra nhiều), SenKey có thể tạm coi là shell tới khi đọc được tiêu đề cửa sổ.
  Agent `goose` không được nhận, vì trùng tên công cụ migration cơ sở dữ liệu `goose` chạy ở dấu nhắc shell.
  Cần mục **Tên tiến trình đang chạy** (Active process name) trong tiêu đề cửa sổ Terminal (Cài đặt Terminal → Hồ sơ → Cửa sổ, mặc định bật);
  tắt mục này thì khi mở nhiều tab vừa agent vừa shell, SenKey thường coi là shell.
  Lệnh có tham số chứa ` — ` (gạch dài có khoảng trắng hai bên) có thể làm đọc sai tiêu đề; khi đó SenKey giữ tiếng Anh.
- Tự cập nhật chỉ chạy với bản phát hành chính thức. Bản tự build thì cập nhật bằng lệnh cài một dòng.

## 🗑️ Gỡ cài đặt

1. Bấm **Vi/En** trên thanh menu → **Thoát SenKey**.
2. Mở **Applications**, kéo **SenKey** vào **Thùng rác**.
3. Vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Trợ năng**, chọn SenKey rồi bấm dấu **−** để xoá khỏi danh sách.

Nếu cài từ mã nguồn, chạy `./uninstall.sh`: script làm cả ba bước trên và xoá luôn cài đặt đã lưu.

## 🏗️ Cấu trúc dự án

```
SenKey/
├── Sources/
│   ├── VietEngine/
│   │   ├── VietnameseEngine.swift          # Telex/VNI/Simple Telex/VIQR, vị trí dấu, kiểm tra hợp lệ, backspace
│   │   ├── EnglishWords.swift              # từ điển tiếng Anh (sinh bằng Tools/EnglishWords/generate.sh)
│   │   ├── TextExpansion.swift             # gõ tắt, viết hoa đầu câu
│   │   ├── HotkeySpec.swift                # phím tắt tuỳ chỉnh, so sánh phiên bản
│   │   ├── KeySound.swift                  # chọn tiếng gõ theo phím
│   │   └── TerminalContext.swift           # nhận agent CLI: tiêu đề Terminal, argv, quyết định agent/shell
│   ├── SenKey/
│   │   ├── KeyboardHook.swift              # CGEventTap, gửi Backspace + Unicode, phím tắt
│   │   ├── Settings.swift                  # cài đặt theo ứng dụng (UserDefaults)
│   │   ├── AppDelegate.swift               # menu bar
│   │   ├── SettingsView.swift              # cửa sổ cài đặt (SwiftUI)
│   │   ├── OnboardingView.swift            # cửa sổ hướng dẫn lần đầu
│   │   ├── Updater.swift                   # tự cập nhật (kiểm chữ ký giống get.sh)
│   │   ├── TypingSound.swift               # phát tiếng máy đánh chữ (AVAudioEngine)
│   │   ├── TerminalProbe.swift             # dò tiến trình nền trong các tty của Terminal.app
│   │   └── Diagnostics.swift               # nhật ký sự kiện, báo lỗi
│   └── EngineTests/main.swift              # 497 test mô phỏng gõ, chạy tự động khi build
├── Resources/Sounds/                       # tiếng máy đánh chữ (CC0, xem bên dưới)
├── Tools/KeyProbe/                         # công cụ ghi log sự kiện phím để debug
├── Tools/EnglishWords/                     # sinh lại từ điển tiếng Anh
├── .github/workflows/build.yml             # CI: test + build trên macOS mỗi lần push
├── build.sh · install.sh · uninstall.sh · make-cert.sh
├── get.sh · package.sh                     # cài bằng một lệnh (kiểm chữ ký) · đóng gói bản phát hành
├── SECURITY.md                             # báo lỗi bảo mật, cách kiểm bản cài
└── LICENSE                                 # MIT
```

Build thủ công: `./build.sh` (dùng `swiftc` trực tiếp, không cần Xcode project hay SwiftPM). Build xong sẽ có file `build/SenKey.app` dạng universal (arm64 + x86_64).

---

## 📄 Giấy phép

[MIT](LICENSE): tự do dùng, sửa, chia sẻ, kể cả cho mục đích thương mại, miễn là giữ lại thông báo bản quyền.

### 🔔 Tiếng máy đánh chữ

Bản thu thật máy **Hermes Precisa 305** của Joseph SARDIN, [BigSoundBank.com](https://bigsoundbank.com), giấy phép
[CC0 1.0](https://bigsoundbank.com/droit.html) (tương đương phạm vi công cộng). Các file trong `Resources/Sounds/` được cắt,
chuyển sang WAV 16-bit mono 44,1 kHz và chỉnh âm lượng từ các bản gốc (AIFF) sau:

| File | Bản gốc | SHA-256 bản gốc |
|---|---|---|
| `key1.wav` | [Typewriter, Key #2842](https://bigsoundbank.com/typewriter-key-s2842.html) | `1f78a12a1278efe1750dabf9eb118f9076d2edd355b35fc07c866989df6ec8fd` |
| `key2.wav`, `key3.wav`, `backspace.wav` | [Typewriter #2 #2835](https://bigsoundbank.com/typewriter-2-s2835.html) | `75e42d3fd88d91183075f1205e8a1ff0dc8757329dabf36ad5b955c39a980390` |
| `space.wav` | [Typewriter, space #2843](https://bigsoundbank.com/typewriter-space-s2843.html) | `7c587e98591563a8325e448331c606ed135c75feec5837b89a228779922626af` |
| `return.wav` | [Typewriter, bell #2 #2845](https://bigsoundbank.com/typewriter-bell-s2845.html) | `0eb636baad1cda0a487a6c9ed7a44f6b294f1a751d25a1bcbfafea861f6f5afb` |

## ☕ Nạp token cho tác giả

SenKey **miễn phí**. Nhưng code này được viết cùng một con AI, và con AI đó **ăn token như uống nước** 🥲

Mỗi lần sửa bug lặp chữ, nó đọc lại `KeyboardHook.swift` từ đầu, suy nghĩ ba trang giấy rồi mới kết luận:
*"À, lỗi do keycode 0"*. Nếu SenKey giúp bạn bớt gõ `viêviệt`, hãy cân nhắc nạp chút năng lượng:

| Gói | Giá | Bạn nhận được |
|---|---|---|
| 🍵 **Trà đá** | [5.000đ](https://img.vietqr.io/image/BIDV-7110435358-qr_only.png?addInfo=Donate%20SenKey&amount=5000) | AI đọc được đúng một câu `import AppKit` |
| ☕ **Cà phê sữa đá** | [20.000đ](https://img.vietqr.io/image/BIDV-7110435358-qr_only.png?addInfo=Donate%20SenKey&amount=20000) | Đủ token để AI xin lỗi *"Bạn nói đúng, tôi đã nhầm"* thêm 3 lần |
| 🍜 **Tô phở** | [50.000đ](https://img.vietqr.io/image/BIDV-7110435358-qr_only.png?addInfo=Donate%20SenKey&amount=50000) | Sửa được một bug. Có thể sinh thêm một bug khác, miễn phí |
| 🧋 **Trà sữa full topping** | [100.000đ](https://img.vietqr.io/image/BIDV-7110435358-qr_only.png?addInfo=Donate%20SenKey&amount=100000) | AI được *thinking* thật sâu thay vì đoán mò |
| 🔋 **Sạc đầy context window** | [500.000đ](https://img.vietqr.io/image/BIDV-7110435358-qr_only.png?addInfo=Donate%20SenKey&amount=500000) | Refactor cả project mà không bị quên đầu quên đuôi |
| 🚀 **Nhà tài trợ kim cương** | [Tuỳ tâm](https://img.vietqr.io/image/BIDV-7110435358-qr_only.png?addInfo=Donate%20SenKey) | Tên bạn được khắc trong một comment `// cảm ơn` ở `VietnameseEngine.swift` |

<div align="center">

<img src="docs/donate-qr.jpg" width="260" alt="Mã VietQR donate">

Quét bằng app ngân hàng bất kỳ (VietQR · Napas 247), MoMo hoặc ZaloPay. Bấm vào **giá** trong bảng để có mã QR điền sẵn số tiền 😉

<sub>Không donate cũng không sao: ⭐ star repo cũng là một dạng token tinh thần.</sub>

</div>

---

<div align="center">
<sub>Làm với ❤️, ☕ và rất nhiều token tại Việt Nam.</sub>
</div>
