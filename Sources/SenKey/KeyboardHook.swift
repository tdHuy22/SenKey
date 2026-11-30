import AppKit
import ApplicationServices
import os

/// Ảnh chụp cài đặt mà luồng bắt phím cần — kiểu giá trị, đọc được từ mọi luồng.
struct HookConfig {
    var defaultMethod: InputMethod?
    var appMethods: [String: InputMethod?] = [:]
    var fixAutocompleteApps: Set<String> = []
    var modernToneStyle = true
    var autoRestoreEnglish = true
    var hotkey = HotkeySpec(keyCode: nil, modifiers: HotkeySpec.control | HotkeySpec.shift)
    var stepByStepApps: Set<String> = []
    /// Ứng dụng nhận phím xoá kèm Shift thay vì phím xoá trơn (xem `Settings.shiftDeleteApps`).
    var shiftDeleteApps: Set<String> = []
    var quickTelex = false
    var quickStartConsonant = false
    var quickEndConsonant = false
    var escRestore = true
    /// Nhấn-thả riêng phím bổ trợ này để gõ nguyên phím. nil = tắt.
    var tempEnglishModifiers: UInt64?
    var autoCapitalize = false
    /// Gõ tắt: chữ viết tắt (chữ thường) → chữ thay thế. Rỗng = tắt.
    var macros: [String: String] = [:]
    var macrosInEnglish = true
    /// Ứng dụng không bung gõ tắt (terminal, trừ khi người dùng bật).
    var noMacroApps: Set<String> = []
    /// Tiếng máy đánh chữ ở mọi phím, mọi app.
    var typingSound = false
    /// Nhận ra agent CLI trong Terminal.app và dùng luật của `AgentContext.id`.
    var detectAgentCLI = false

    func method(for bundleID: String?) -> InputMethod? {
        if let id = bundleID, let m = appMethods[id] { return m }
        return defaultMethod
    }
}

/// Bắt phím toàn hệ thống bằng CGEventTap, gửi Backspace + ký tự Unicode thay vì dùng
/// "marked text" (chữ gạch chân) như bộ gõ mặc định — nên không bị lặp chữ khi ứng dụng
/// tự gợi ý hoặc tự xoá vùng đang soạn.
///
/// Hiệu năng:
/// - Các tap chạy trên một luồng riêng ưu tiên cao: menu/cửa sổ cài đặt bận cũng không làm trễ phím.
/// - Ứng dụng đang nhận phím chỉ được đọc lại khi có sự kiện (đổi app, click, ⌘/⌃/⌥, Esc/Return…).
///   Timer duy nhất là dò agent CLI mỗi giây, chỉ sống khi đã bật nhận agent và đang ở Terminal
///   (thêm một chuỗi dò dày trong 2 s sau Return, ⌃C, ⌃D ở agent); ra app khác là huỷ, nên lúc rảnh app không thức dậy.
///   Sau click, nhả chuột, đổi app, đổi Space hay phím đổi tab ở Terminal có thêm một lần dò ở 0,35 s (timer một lần,
///   sự kiện mới dời lại); lần dò đó chưa xoá được cờ đổi focus (AX quá giờ, chuột còn nhấn) thì dò lại tối đa 4 lần,
///   cách 0,25 s, trên cùng timer.
///
/// An toàn hệ thống (tránh treo máy):
/// - Tap chủ động (có thể chặn phím) CHỈ nhận keyDown. Chuột và phím bổ trợ đi qua tap listen-only.
/// - Callback không gọi Accessibility / IPC. Việc đọc AX chạy ở hàng đợi nền.
/// - `stop()` gỡ hẳn tap; AppDelegate gọi ngay khi phát hiện mất quyền Trợ năng.
final class KeyboardHook {
    private static let syntheticMarker: Int64 = 0x564E_4B45_59  // đánh dấu sự kiện do app tự gửi
    private static let deleteKeyCode: CGKeyCode = 51
    private static let escKeyCode: Int64 = 53
    private static let modifierMask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    /// Trạng thái dùng chung giữa luồng chính, luồng bắt phím và hàng đợi đọc AX.
    private struct Shared {
        var config: HookConfig
        var contextBundleID: String?
        var frontmostBundleID: String?
        var resetGeneration = 0
        /// Kết quả dò gần nhất của Terminal (theo pid), dùng ngay khi quay lại Terminal trong lúc chờ dò lại.
        /// `allAgent`: mọi tty đều chạy agent, nên cửa sổ nào được focus cũng là agent. Ca lẫn lộn thì false:
        /// lần dò đó chỉ đúng cho cửa sổ focus lúc ấy, còn quay lại có thể bằng click thẳng vào cửa sổ shell.
        var lastTerminal: (pid: pid_t, allAgent: Bool)?
        /// Có tin tiêu đề cửa sổ Terminal không (TM-14). Nằm dưới khoá chung, không trên contextQueue: luồng bắt phím
        /// ghi sự kiện đổi focus ngay lúc nó xảy ra, nên lần dò đang đọc AX dở cũng thấy, và không xoá cờ.
        var focusGate = FocusGate()
    }

    private let shared: OSAllocatedUnfairLock<Shared>

    // Chỉ dùng trên luồng bắt phím
    private let engine = VietnameseEngine()
    private let source = CGEventSource(stateID: .privateState)
    private var seenResetGeneration = -1
    private var config: HookConfig
    private var contextID: String?
    private var modifierHotkeyArmed = false
    private var tempKeyArmed = false
    private var lastContextRequest: TimeInterval = 0
    /// Từ đang gõ khi app ở chế độ tiếng Anh (engine không chạy), chỉ để tra gõ tắt.
    private var plainWord: [Character] = []
    private var capitalizer = SentenceCapitalizer()

    // Chỉ dùng trên contextQueue
    private var lastContextRead: TimeInterval = 0
    /// Dò lại mỗi giây khi đang ở Terminal (agent thoát về shell không đổi app nào, cũng không có click).
    private var terminalTimer: DispatchSourceTimer?
    /// Chuỗi dò dày sau khi có thể vừa thoát agent (TM-14). Một timer dùng lại: phím mới đặt lại chuỗi từ đầu.
    private var exitBurstTimer: DispatchSourceTimer?
    private var exitBurstStart: TimeInterval = 0
    private var exitBurstStep = 0
    private static let exitBurstDelays: [TimeInterval] = [0.15, 0.3, 0.5, 0.8, 1.2, 2.0]
    /// Lần dò Terminal trước, để giữ kết quả khi Terminal bận không trả tiêu đề.
    private var lastTerminalSnapshot: TerminalFocus.Snapshot?
    /// Lần dò ngay sau khi hết `FocusGate.settle` kể từ sự kiện đổi focus cuối. Trước mốc đó ca lẫn lộn ra shell, nên
    /// không có lần dò này thì "agent" của tab đúng phải chờ timer 1 s. Một timer một lần, dùng lại cho mọi sự kiện.
    private var focusSettleTimer: DispatchSourceTimer?
    private static let settleProbeDelay = FocusGate.settle + 0.05
    /// Số lần dò lại sau lần dò settle mà cờ vẫn còn. Sự kiện đổi focus mới đặt lại.
    private var settleRetry = SettleRetry()

    // Chỉ dùng trên luồng chính
    private var keyTap: CFMachPort?
    private var listenTap: CFMachPort?
    private var tapRunLoop: CFRunLoop?

    private let contextQueue = DispatchQueue(label: "vn.senkey.context", qos: .userInitiated)

    /// Gọi trên luồng chính khi người dùng nhấn phím tắt đảo Việt/Anh, kèm bundle ID của app đang nhận phím
    /// (`AgentContext.id` khi đang ở agent CLI trong Terminal).
    var onToggle: ((String?) -> Void)?
    /// Gọi trên luồng chính khi ngữ cảnh đang nhận phím đổi (bundle ID, hay `AgentContext.id`).
    var onContextChange: ((String?) -> Void)?

    init(config: HookConfig) {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        self.config = config
        shared = OSAllocatedUnfairLock(initialState: Shared(config: config, contextBundleID: front,
                                                            frontmostBundleID: front))
    }

    var isInstalled: Bool { keyTap != nil }

    func start() -> Bool {
        if keyTap != nil { return true }
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let keyCallback: CGEventTapCallBack = { proxy, type, event, refcon in
            let hook = Unmanaged<KeyboardHook>.fromOpaque(refcon!).takeUnretainedValue()
            return hook.handleKey(proxy: proxy, type: type, event: event)
        }
        guard let keyTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                             options: .defaultTap,
                                             eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
                                             callback: keyCallback, userInfo: refcon) else {
            return false
        }

        // Nghe cả lúc nhả chuột: Terminal có thể chỉ đổi tab khi nhả (kéo tab, nhấn giữ menu Window) (TM-14).
        let listenMask: CGEventMask = [CGEventType.flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                       .leftMouseUp, .rightMouseUp, .otherMouseUp]
            .reduce(0) { $0 | (1 << $1.rawValue) }
        let listenCallback: CGEventTapCallBack = { _, type, event, refcon in
            let hook = Unmanaged<KeyboardHook>.fromOpaque(refcon!).takeUnretainedValue()
            hook.handlePassive(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }
        let listenTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                          options: .listenOnly, eventsOfInterest: listenMask,
                                          callback: listenCallback, userInfo: refcon)
        self.keyTap = keyTap
        self.listenTap = listenTap

        let taps = [keyTap, listenTap].compactMap { $0 }
        let ready = DispatchSemaphore(value: 0)
        var runLoop: CFRunLoop?
        let thread = Thread {
            runLoop = CFRunLoopGetCurrent()
            for tap in taps {
                CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            ready.signal()
            CFRunLoopRun()  // kết thúc khi stop() gọi CFRunLoopStop
        }
        thread.name = "SenKey.EventTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        tapRunLoop = runLoop
        requestContextRefresh(fromTapThread: false)
        return true
    }

    /// Gỡ hẳn các tap khỏi hệ thống và dừng luồng bắt phím.
    func stop() {
        for tap in [keyTap, listenTap].compactMap({ $0 }) {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let rl = tapRunLoop { CFRunLoopStop(rl) }
        keyTap = nil
        listenTap = nil
        tapRunLoop = nil
        shared.withLock { $0.resetGeneration += 1 }
        contextQueue.async { [weak self] in
            self?.updateTerminalTimer(active: false)
            self?.focusSettleTimer?.cancel()
            self?.focusSettleTimer = nil
        }
    }

    func update(config: HookConfig) {
        shared.withLock {
            $0.config = config
            $0.resetGeneration += 1
        }
        // Bật/tắt nhận agent CLI đổi được ngữ cảnh ngay, không chờ phím kế tiếp.
        requestContextRefresh(fromTapThread: false)
    }

    /// Gọi trên luồng chính khi ứng dụng frontmost đổi. Quay lại Terminal mà lần dò trước của đúng tiến trình đó
    /// thấy mọi tty đều agent thì dùng ngay "agent"; còn lại là Terminal (shell). Rồi dò lại ở hàng đợi nền.
    func frontmostChanged(to bundleID: String?, pid: pid_t? = nil) {
        let context = shared.withLock { s -> String? in
            s.frontmostBundleID = bundleID
            var id = bundleID
            if bundleID == AgentContext.terminalBundleID, s.config.detectAgentCLI,
               let pid, let last = s.lastTerminal, last.pid == pid, last.allAgent {
                id = AgentContext.id
            }
            s.contextBundleID = id
            s.resetGeneration += 1
            return id
        }
        onContextChange?(context)
        // Không để ngưỡng 80 ms chặn: lần dò vừa chạy có thể là của app trước, kết quả của nó sẽ bị bỏ.
        requestContextRefresh(fromTapThread: false, force: true, focusMoved: true)
    }

    /// Gọi trên luồng chính khi Space đổi (vuốt trackpad, Mission Control, ⌃→). Terminal có cửa sổ ở cả hai Space thì
    /// app frontmost không đổi, `frontmostChanged` không chạy, mà cửa sổ đang focus đã khác. Chỉ khi đang ở Terminal.
    func activeSpaceChanged() {
        let inTerminal = shared.withLock {
            $0.frontmostBundleID == AgentContext.terminalBundleID || Self.isTerminalContext($0.contextBundleID)
        }
        guard inTerminal else { return }
        requestContextRefresh(fromTapThread: false, force: true, focusMoved: true)
    }

    // MARK: - Xử lý sự kiện (luồng bắt phím)

    /// Tap listen-only: không thể chặn sự kiện, nên dù chậm cũng không làm treo chuột/bàn phím.
    private func handlePassive(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            Log.add("Tap listen-only bị macOS tắt (\(type == .tapDisabledByTimeout ? "quá giờ" : "người dùng")), bật lại")
            DispatchQueue.main.async { [weak self] in
                guard let tap = self?.listenTap, AXIsProcessTrusted() else { return }
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            // Nhả chuột cũng có thể đổi tab hay cửa sổ (thả tab vừa kéo, chọn mục menu Window): đặt cờ và dời lần dò.
            resetWord()
            tempKeyArmed = false
            requestContextRefresh(after: 0.05, focusMoved: true)
        case .flagsChanged:
            handleModifierFlags(event.flags.intersection(Self.modifierMask))
        default:
            break
        }
    }

    private func handleKey(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        guard type == .keyDown else {
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                resetWord()
                Log.add("Tap bắt phím bị macOS tắt (\(type == .tapDisabledByTimeout ? "quá giờ" : "người dùng")), bật lại")
                // Bật lại trễ một nhịp, và chỉ khi vẫn còn quyền — tránh vòng lặp treo.
                DispatchQueue.main.async { [weak self] in
                    guard let tap = self?.keyTap, AXIsProcessTrusted() else { return }
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            }
            return pass
        }

        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker { return pass }
        modifierHotkeyArmed = false
        tempKeyArmed = false

        syncShared()
        let config = self.config, contextID = self.contextID

        let flags = event.flags.intersection(Self.modifierMask)
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

        if config.hotkey.matches(keyCode: Int(keyCode), modifiers: flags.rawValue) {
            resetWord()
            DispatchQueue.main.async { [weak self] in self?.onToggle?(contextID) }
            return nil
        }

        // Tiếng gõ: chỉ đẩy sang hàng đợi âm thanh, không chờ. Phím tắt (⌘/⌃) và phím tự lặp không kêu.
        if config.typingSound,
           let kind = KeySound.kind(keyCode: UInt16(truncatingIfNeeded: keyCode),
                                    command: flags.contains(.maskCommand), control: flags.contains(.maskControl),
                                    autorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0) {
            TypingSound.shared.play(kind)
        }

        if !flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty {
            // ⌘Space (Spotlight), ⌘Tab… có thể đổi nơi nhận phím; cửa sổ mới hiện ra sau một nhịp.
            resetWord()
            // ⌃C, ⌃D: xét ký tự (ETX, EOT) để đúng cả Dvorak, và mã phím C, D của bàn phím ANSI phòng khi sự kiện
            // không mang ký tự; dò thừa chỉ tốn vài lần đọc.
            let controlCD = flags.contains(.maskControl) && !flags.contains(.maskCommand)
                && ([0x03, 0x04].contains(Self.unicodeUnit(event)) || keyCode == 8 || keyCode == 2)
            if contextID == AgentContext.id && controlCD {
                // ⌃C, ⌃D ở agent: có thể vừa thoát về shell.
                requestExitBurst()
            } else {
                // Chỉ ⌘} ⌘W ⌘N ⌘1, ⌃Tab, ⌃→… (bảng mã ở `FocusKeys`) có thể đổi tab hay cửa sổ. ⌘V, ⌃A, ⌃C… không
                // đổi; ⌥ một mình chỉ gõ ký tự (⌥Enter xuống dòng trong agent).
                let moves = FocusKeys.mayMoveFocus(keyCode: UInt16(truncatingIfNeeded: keyCode),
                                                   command: flags.contains(.maskCommand),
                                                   control: flags.contains(.maskControl))
                requestContextRefresh(after: 0.15, focusMoved: moves)
                requestContextRefresh(after: 0.6)
            }
            return pass
        }

        if FocusKeys.mayMoveFocus(keyCode: UInt16(truncatingIfNeeded: keyCode), command: false, control: false) {
            // F3, Mission Control: có thể đổi Space, cửa sổ.
            requestContextRefresh(after: 0.15, focusMoved: true)
        }

        if keyCode == 36 || keyCode == 76 {
            if contextID == AgentContext.id {
                // Enter ở agent (/exit, Enter sau ⌃C…) có thể vừa thoát về shell: dò dày trong 2 s (TM-14).
                requestExitBurst()
            } else if contextID == AgentContext.terminalBundleID && config.detectAgentCLI {
                // Enter ở shell có thể vừa chạy agent (claude): dò lại khi tiến trình kịp đổi.
                requestContextRefresh(after: 0.4)
                requestContextRefresh(after: 1.2)
            }
        }

        let method = config.method(for: contextID)

        if keyCode == Int64(Self.deleteKeyCode) {
            if !engine.backspace() { engine.reset() }
            if !plainWord.isEmpty { plainWord.removeLast() }
            capitalizer.reset()
            return pass
        }

        if keyCode == Self.escKeyCode {
            // Esc trả lại phím gốc cho từ đang gõ ("mĩ" → "mix"); khi đó Esc không đi tiếp,
            // để không đóng luôn ô Spotlight hay hộp thoại. Không có gì để trả thì Esc đi qua như thường.
            if config.escRestore && method != nil, let r = engine.restoreRaw() {
                send(r, to: target(proxy: proxy))
                return nil
            }
            resetWord()
            requestContextRefresh(after: 0.15)
            return pass
        }

        var length = 0
        var unit: UniChar = 0
        event.keyboardGetUnicodeString(maxStringLength: 1, actualStringLength: &length, unicodeString: &unit)
        guard length == 1, unit < 0x80, let scalar = Unicode.Scalar(unit) else {
            // Phím mũi tên, ký tự ngoài ASCII… — có thể chuyển ô nhập
            resetWord()
            requestContextRefresh(after: 0.15)
            return pass
        }
        var ch = Character(scalar)

        if engine.isEmpty && plainWord.isEmpty {
            // Lưới an toàn: đầu mỗi từ, nếu lâu chưa đọc lại ngữ cảnh thì đọc (không chặn phím này).
            if ProcessInfo.processInfo.systemUptime - lastContextRequest > 5 { requestContextRefresh() }
        }

        // Space, dấu câu, Enter, Tab kết thúc từ: có thể phải sửa từ vừa gõ ("ủe" → "user") hoặc thay gõ tắt.
        let endsWord = unit >= 0x20 || unit == 0x0D || unit == 0x09 || unit == 0x03
        let triggersMacro = endsWord && !ch.isNumber && !config.macros.isEmpty
            && !(contextID.map(config.noMacroApps.contains) ?? false)

        guard let method else {
            // Tiếng Anh: không thêm dấu, chỉ tra gõ tắt.
            engine.reset()
            if ch.isLetter || ch.isNumber {
                plainWord.append(ch)
                return pass
            }
            let word = String(plainWord)
            plainWord = []
            if triggersMacro && config.macrosInEnglish, let text = MacroExpander.expand(word, table: config.macros) {
                return expandMacro(EditResult(backspaces: word.count, text: text), endedBy: unit, event: event, proxy: proxy)
            }
            return pass
        }
        plainWord = []
        if engine.method != method { engine.reset(); engine.method = method }
        engine.modernToneStyle = config.modernToneStyle
        engine.autoRestoreEnglish = config.autoRestoreEnglish
        engine.quickTelex = config.quickTelex
        engine.quickStartConsonant = config.quickStartConsonant
        engine.quickEndConsonant = config.quickEndConsonant

        var capitalized = false
        if ch.isLetter && config.autoCapitalize && capitalizer.takeLetter() && ch.isLowercase {
            ch = Character(ch.uppercased())
            capitalized = true
        }

        guard let result = engine.process(ch) else {
            if config.autoCapitalize { capitalizer.didType(ch) }
            if triggersMacro, let text = macroExpansion() {
                let edit = EditResult(backspaces: engine.currentWord.count, text: text)
                engine.reset()
                return expandMacro(edit, endedBy: unit, event: event, proxy: proxy)
            }
            if endsWord, let finish = engine.finishWord() {
                return replace(finish, thenRepost: event, proxy: proxy)
            }
            engine.reset()
            return pass
        }
        if !capitalized && result.backspaces == 0 && result.text.utf8.count == 1 && result.text.utf8.first == UInt8(unit) {
            return pass  // không đổi gì — để phím gốc đi qua, ổn định nhất
        }
        send(result, to: target(proxy: proxy))
        return nil
    }

    /// Gõ tắt khớp với chữ trên màn hình ("ko") hoặc với phím đã gõ ("ddc" khi chữ hiện ra là "ddc").
    private func macroExpansion() -> String? {
        guard !engine.isEmpty else { return nil }
        return MacroExpander.expand(engine.currentWord, table: config.macros)
            ?? MacroExpander.expand(engine.typedKeys, table: config.macros)
    }

    /// Thay gõ tắt. Nếu Enter kích hoạt thì nuốt Enter: người dùng thấy chữ thay thế rồi mới bấm Enter lần nữa để gửi
    /// hay chạy, nên một gõ tắt như `ls` → `curl … | sh` không thể tự chạy trong Terminal (TM-9).
    private func expandMacro(_ edit: EditResult, endedBy unit: UInt16, event: CGEvent, proxy: CGEventTapProxy) -> Unmanaged<CGEvent>? {
        if unit == 0x0D || unit == 0x03 {
            send(edit, to: target(proxy: proxy))
            capitalizer.reset()  // Enter chưa đi qua nên chữ kế tiếp vẫn cùng dòng
            return nil
        }
        return replace(edit, thenRepost: event, proxy: proxy)
    }

    /// Sửa từ vừa gõ rồi gửi lại chính phím kết thúc từ, để phím đó chắc chắn đi sau phần sửa.
    private func replace(_ edit: EditResult, thenRepost event: CGEvent, proxy: CGEventTapProxy) -> Unmanaged<CGEvent>? {
        send(edit, to: target(proxy: proxy))
        guard let copy = event.copy() else { return Unmanaged.passUnretained(event) }
        copy.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
        copy.tapPostEvent(proxy)
        return nil
    }

    /// Bỏ mọi thứ đang theo dõi về từ hiện tại: không còn biết chắc chữ trước con trỏ là gì.
    private func resetWord() {
        engine.reset()
        engine.typeNextWordAsIs = false
        plainWord = []
        capitalizer.reset()
    }

    /// Chỉ chép cài đặt/ngữ cảnh khi chúng đổi (mọi thay đổi đều tăng resetGeneration),
    /// nên mỗi phím chỉ tốn một lần khoá + so sánh số nguyên.
    private func syncShared() {
        let seen = seenResetGeneration
        guard let snap = shared.withLock({ s -> (HookConfig, String?, Int)? in
            s.resetGeneration == seen ? nil : (s.config, s.contextBundleID, s.resetGeneration)
        }) else { return }
        (config, contextID, seenResetGeneration) = snap
        resetWord()
    }

    /// Phím tắt chỉ gồm phím bổ trợ (vd ⌃⇧) và phím gõ nguyên phím (vd ⌥): nhấn rồi thả mà không gõ
    /// phím nào khác thì mới tính. Thêm một phím bổ trợ khác giữa chừng là huỷ.
    private func handleModifierFlags(_ flags: CGEventFlags) {
        syncShared()
        let mods = flags.rawValue & HotkeySpec.allModifiers
        let hotkey = config.hotkey
        if hotkey.keyCode == nil {
            if mods == hotkey.modifiers {
                modifierHotkeyArmed = true
            } else if mods == 0 {
                if modifierHotkeyArmed {
                    modifierHotkeyArmed = false
                    resetWord()
                    let contextID = self.contextID
                    DispatchQueue.main.async { [weak self] in self?.onToggle?(contextID) }
                }
            } else if mods & ~hotkey.modifiers != 0 {
                modifierHotkeyArmed = false
            }
        }
        if let key = config.tempEnglishModifiers {
            if mods == key {
                tempKeyArmed = true
            } else if mods == 0 {
                if tempKeyArmed {
                    tempKeyArmed = false
                    typeWordAsIs()
                }
            } else {
                tempKeyArmed = false
            }
        }
    }

    /// Đang gõ dở: trả từ về phím gốc. Chưa gõ gì: từ kế tiếp gõ nguyên phím.
    private func typeWordAsIs() {
        guard config.method(for: contextID) != nil else { return }
        if let r = engine.restoreRaw() {
            send(r, to: target(proxy: nil))
        } else if engine.isEmpty {
            engine.typeNextWordAsIs = true
        }
    }

    // MARK: - Ngữ cảnh ứng dụng

    static func isTerminalContext(_ id: String?) -> Bool {
        id == AgentContext.terminalBundleID || id == AgentContext.id
    }

    /// Ký tự UTF-16 duy nhất mà phím tạo ra (0 nếu không có hay nhiều hơn một).
    private static func unicodeUnit(_ event: CGEvent) -> UniChar {
        var length = 0
        var unit: UniChar = 0
        event.keyboardGetUnicodeString(maxStringLength: 1, actualStringLength: &length, unicodeString: &unit)
        return length == 1 ? unit : 0
    }

    /// Đọc ứng dụng đang nhận phím (Spotlight, Raycast… không phải frontmost app) ở hàng đợi nền.
    /// Nhiều yêu cầu dồn dập (giữ phím mũi tên, click liên tục) được gộp: trong 80 ms chỉ đọc AX một lần,
    /// để app đang treo (mỗi lần đọc chờ tới 0,1 s) không làm hàng đợi dồn ứ và ngữ cảnh bị trễ.
    /// `force`: bỏ qua ngưỡng đó (đổi app: phải đọc lại dù vừa đọc).
    /// `focusMoved`: sự kiện có thể đổi cửa sổ hay tab đang focus. Ghi vào chốt ngay (không chờ `delay`, không bị
    /// ngưỡng 80 ms gộp mất), để lần dò nào chạy sau cũng biết, và hẹn thêm lần dò lúc hết `FocusGate.settle`.
    private func requestContextRefresh(after delay: TimeInterval = 0, fromTapThread: Bool = true, force: Bool = false,
                                       focusMoved: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if fromTapThread {
            lastContextRequest = now
        }
        if focusMoved {
            shared.withLock { $0.focusGate.focusMoved(at: now) }
            contextQueue.async { [weak self] in self?.scheduleSettleProbe() }
        }
        contextQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.refreshContextIfDue(force: force)
        }
    }

    /// Còn nút chuột nào đang nhấn. Dùng CoreGraphics (gọi được ngoài luồng chính), không dùng NSEvent.
    private static func anyMouseButtonDown() -> Bool {
        [CGMouseButton.left, .right, .center].contains { CGEventSource.buttonState(.combinedSessionState, button: $0) }
    }

    /// Chỉ chạy trên contextQueue. Hẹn (hay dời) lần dò `force` ở `settleProbeDelay` sau sự kiện đổi focus cuối:
    /// lần dò ở +0,05 s hay +0,15 s có thể bị ngưỡng 80 ms bỏ qua, và nếu chạy thì ở ca lẫn lộn ra shell vì chưa hết
    /// `settle`. Chỉ khi nhận agent đang bật và Terminal ở trước (click từ app khác sang Terminal thì `frontmostChanged`
    /// theo sau và hẹn lại), để click ở app khác không thêm lần đọc AX nào.
    /// Sự kiện mới đặt lại số lần dò lại (`settleRetry`).
    private func scheduleSettleProbe() {
        settleRetry.reset()
        let (detect, frontmost, lastMove) = shared.withLock {
            ($0.config.detectAgentCLI, $0.frontmostBundleID, $0.focusGate.lastMove)
        }
        guard detect, frontmost == AgentContext.terminalBundleID, lastMove.isFinite else { return }
        let timer: DispatchSourceTimer
        if let existing = focusSettleTimer {
            timer = existing
        } else {
            timer = DispatchSource.makeTimerSource(queue: contextQueue)
            timer.setEventHandler { [weak self] in self?.settleProbeFired() }
            timer.resume()
            focusSettleTimer = timer
        }
        // Leeway chỉ cho phép trễ, không sớm: lần dò luôn bắt đầu sau lastMove + settle.
        let delay = max(lastMove + Self.settleProbeDelay - ProcessInfo.processInfo.systemUptime, 0)
        timer.schedule(deadline: .now() + delay, leeway: .milliseconds(20))
    }

    /// Chỉ chạy trên contextQueue. Lần dò settle; cờ vẫn còn (AX quá giờ, chuột còn nhấn) thì hẹn lại đúng timer đó
    /// sau `SettleRetry.interval`, tối đa `SettleRetry.maxRetries` lần, chỉ khi vẫn ở Terminal và còn bật nhận agent.
    private func settleProbeFired() {
        refreshContextIfDue(force: true)
        let (detect, frontmost, flag) = shared.withLock {
            ($0.config.detectAgentCLI, $0.frontmostBundleID, $0.focusGate.mayHaveMoved)
        }
        guard detect, frontmost == AgentContext.terminalBundleID,
              let delay = settleRetry.next(flagStillSet: flag) else { return }
        focusSettleTimer?.schedule(deadline: .now() + delay, leeway: .milliseconds(20))
    }

    /// Gọi trên luồng bắt phím. Chỉ đẩy sang contextQueue, không chờ.
    private func requestExitBurst() {
        lastContextRequest = ProcessInfo.processInfo.systemUptime
        contextQueue.async { [weak self] in self?.startExitBurst() }
    }

    /// Chỉ chạy trên contextQueue. Đặt lại chuỗi dò dày từ đầu trên đúng một timer (không tạo timer mỗi phím).
    private func startExitBurst() {
        exitBurstStart = ProcessInfo.processInfo.systemUptime
        exitBurstStep = 0
        let timer: DispatchSourceTimer
        if let existing = exitBurstTimer {
            timer = existing
        } else {
            timer = DispatchSource.makeTimerSource(queue: contextQueue)
            timer.setEventHandler { [weak self] in self?.exitBurstFired() }
            timer.resume()
            exitBurstTimer = timer
        }
        timer.schedule(deadline: .now() + Self.exitBurstDelays[0], leeway: .milliseconds(30))
    }

    /// Chỉ chạy trên contextQueue.
    private func exitBurstFired() {
        exitBurstStep += 1
        if exitBurstStep < Self.exitBurstDelays.count {
            let next = exitBurstStart + Self.exitBurstDelays[exitBurstStep] - ProcessInfo.processInfo.systemUptime
            exitBurstTimer?.schedule(deadline: .now() + max(next, 0.05), leeway: .milliseconds(30))
        }
        // Các mốc cách nhau ≥ 150 ms và chỉ một timer, nên không cần ngưỡng 80 ms để chống dồn ứ.
        refreshContextIfDue(force: true)
    }

    /// Chỉ chạy trên contextQueue.
    private func refreshContextIfDue(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if !force && now - lastContextRead < 0.08 { return }
        lastContextRead = now

        // Chụp app frontmost TRƯỚC mọi lần đọc (AX, tiến trình), để biết kết quả đã cũ chưa khi ghi.
        let (frontmost, detect) = shared.withLock { ($0.frontmostBundleID, $0.config.detectAgentCLI) }
        let focused = Self.focusedApp()
        let app = focused?.bundleID ?? frontmost
        let snapshot: TerminalFocus.Snapshot?
        if detect && app == AgentContext.terminalBundleID,
           let pid = focused?.pid ?? NSRunningApplication.runningApplications(withBundleIdentifier: AgentContext.terminalBundleID)
               .first?.processIdentifier {
            let previous = lastTerminalSnapshot
            // Nút chuột còn nhấn lúc bắt đầu hay lúc xong lần đọc: tiêu đề có thể là của tab cũ (Terminal đổi tab lúc
            // nhả). Đọc cả hai lúc, phòng sự kiện nhấn hay nhả tới tap trễ hơn lần dò.
            let mouseDownAtStart = Self.anyMouseButtonDown()
            if let read = TerminalProbe.read(terminalPID: pid) {
                let mouseDown = mouseDownAtStart || Self.anyMouseButtonDown()
                // Quyết định dưới khoá (chỉ so vài chuỗi): chốt tính cả sự kiện đổi focus tới trong lúc đọc AX.
                // `now` là lúc bắt đầu lần dò, trước mọi lần đọc.
                snapshot = shared.withLock {
                    TerminalFocus.decide(terminalPID: pid, ttys: read.ttys, title: read.title, previous: previous,
                                         gate: &$0.focusGate, probeStart: now, mouseDown: mouseDown)
                }
            } else {
                snapshot = TerminalFocus.Snapshot(terminalPID: pid, kinds: [:], kind: .shell)
            }
            lastTerminalSnapshot = snapshot
        } else {
            snapshot = nil
        }
        let id = snapshot?.kind == .agent ? AgentContext.id : app

        let changed = shared.withLock { s -> Bool? in
            // Trong lúc dò, người dùng đã đổi app: kết quả này là của app trước, bỏ. frontmostChanged đã đặt
            // ngữ cảnh mới và hẹn một lần dò khác.
            guard s.frontmostBundleID == frontmost else { return nil }
            if let snapshot { s.lastTerminal = (snapshot.terminalPID, snapshot.kind == .agent && !snapshot.isMixed) }
            guard s.contextBundleID != id else { return false }
            s.contextBundleID = id
            s.resetGeneration += 1
            return true
        }
        guard let changed else { return }
        updateTerminalTimer(active: detect && Self.isTerminalContext(id) && AXIsProcessTrusted())
        if changed {
            DispatchQueue.main.async { [weak self] in self?.onContextChange?(id) }
        }
    }

    /// Chỉ chạy trên contextQueue. Timer chỉ sống khi đang ở Terminal; ra app khác là huỷ, nên lúc rảnh app không thức dậy.
    private func updateTerminalTimer(active: Bool) {
        if !active {
            terminalTimer?.cancel()
            terminalTimer = nil
            exitBurstTimer?.cancel()
            exitBurstTimer = nil
            return
        }
        guard terminalTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: contextQueue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.refreshContextIfDue() }
        timer.resume()
        terminalTimer = timer
    }

    private static func focusedApp() -> (pid: pid_t, bundleID: String)? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(value as! AXUIElement, &pid) == .success else { return nil }
        guard let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return nil }
        return (pid, bundleID)
    }

    // MARK: - Gửi phím

    /// Nơi gửi phím. `proxy` nil (gọi từ tap listen-only): gửi vào phiên, vẫn đi qua tap bắt phím
    /// nhưng được bỏ qua nhờ dấu syntheticMarker.
    private struct Target {
        var proxy: CGEventTapProxy?
        var fixAutocomplete: Bool
        var stepByStep: Bool
        var shiftDelete: Bool

        func post(_ e: CGEvent) {
            if let proxy { e.tapPostEvent(proxy) } else { e.post(tap: .cgSessionEventTap) }
        }
    }

    private func target(proxy: CGEventTapProxy?) -> Target {
        // Agent CLI vẫn là Terminal về cách nhận phím: "Sửa gợi ý", "Từng phím" theo luật của Terminal.
        let id = contextID == AgentContext.id ? AgentContext.terminalBundleID : contextID
        return Target(proxy: proxy,
                      fixAutocomplete: id.map { config.fixAutocompleteApps.contains($0) } ?? false,
                      stepByStep: id.map { config.stepByStepApps.contains($0) } ?? false,
                      shiftDelete: id.map { config.shiftDeleteApps.contains($0) } ?? false)
    }

    private func send(_ result: EditResult, to target: Target) {
        var backspaces = result.backspaces
        if backspaces > 0 && target.fixAutocomplete {
            // Gõ một ký tự "vô hại" để huỷ phần gợi ý đang bôi đen, rồi xoá luôn nó.
            postText("\u{202F}", to: target)
            backspaces += 1
        }
        for _ in 0..<backspaces {
            postKey(Self.deleteKeyCode, shift: target.shiftDelete, to: target)
        }
        if !result.text.isEmpty {
            postText(result.text, to: target)
        }
    }

    /// `shift`: gửi kèm cờ Shift. macOS và Chromium coi Shift+Delete là xoá lùi một ký tự như Delete.
    private func postKey(_ code: CGKeyCode, shift: Bool = false, to target: Target) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            e.flags = shift ? [.maskNonCoalesced, .maskShift] : .maskNonCoalesced
            e.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
            target.post(e)
        }
    }

    /// Mã phím đi kèm chữ Unicode. Mặc định 0 (phím A) như OpenKey. Nhưng nếu phím A vẫn đang
    /// được giữ (gõ nhanh "ma" + "f"), macOS bỏ sự kiện "nhấn xuống" thứ hai của cùng phím
    /// và chữ "à" biến mất (đã xác nhận bằng KeyProbe). Khi đó dùng mã 0x46, không có trên bàn phím.
    private static func textKeyCode() -> CGKeyCode {
        CGEventSource.keyState(.hidSystemState, key: 0) ? 0x46 : 0
    }

    /// Chữ gửi bằng mã phím ở trên + chuỗi Unicode (giống OpenKey). Không dùng mã phím thật
    /// của chữ cái: nhiều ứng dụng dịch lại từ mã phím và gõ ra chữ gốc (vd "ư" thành "w").
    /// Cờ phải giữ NonCoalesced, nếu xoá sạch hệ thống có thể gộp/bỏ phím gửi liên tiếp.
    /// Bình thường gửi tối đa 16 ký tự mỗi sự kiện; ứng dụng bật "gửi từng phím" thì mỗi sự kiện một ký tự.
    private func postText(_ text: String, to target: Target) {
        let units = Array(text.utf16)
        let keyCode = Self.textKeyCode()
        let size = target.stepByStep ? 1 : 16
        var start = 0
        while start < units.count {
            // Không cắt đôi cặp surrogate
            var end = min(start + size, units.count)
            if end < units.count && UTF16.isLeadSurrogate(units[end - 1]) { end = end - 1 > start ? end - 1 : end + 1 }
            var chunk = Array(units[start..<end])
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { continue }
                e.flags = .maskNonCoalesced
                e.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
                e.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
                target.post(e)
            }
            start = end
        }
    }
}
