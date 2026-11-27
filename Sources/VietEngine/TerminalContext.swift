import Foundation

/// Ngữ cảnh ảo "agent CLI (claude, opencode…) đang chạy trong Terminal.app". Dùng như một bundle ID
/// trong luật theo ứng dụng, để agent gõ tiếng Việt còn dấu nhắc shell trong cùng Terminal vẫn tiếng Anh.
public enum AgentContext {
    public static let id = "vn.senkey.context.agent-cli"
    /// Chỉ nhận ra agent trong Terminal.app (đọc được tiêu đề cửa sổ và cây tiến trình).
    public static let terminalBundleID = "com.apple.Terminal"
    public static let displayName = "Agent CLI trong Terminal"
}

/// Tách bộ đệm `KERN_PROCARGS2` của một tiến trình. Bố cục (XNU `exec_extract_strings`, đo lại trên macOS 27):
/// int32 argc (thứ tự byte của máy), rồi vùng chuỗi: đường dẫn chương trình kết thúc bằng NUL, NUL đệm tới khi
/// độ dài vùng chuỗi chia hết cho 8, argc chuỗi argv kết thúc bằng NUL, rồi biến môi trường.
/// Chỉ bỏ đúng số NUL đệm đó: argv[0] rỗng cũng chỉ là một NUL, bỏ nhầm nó thì đọc lố một chuỗi sang biến môi trường.
/// Phần biến môi trường có thể chứa token nên không bao giờ được trả về (TM-13): dừng sau argc hay `maxArgs`
/// chuỗi, mỗi chuỗi tối đa `maxLen` byte. Bộ đệm cụt hay argc sai thì trả phần đọc được, không đọc tràn.
public enum ProcArgs {
    /// Kích thước con trỏ của tiến trình 64-bit: vùng chuỗi được đệm tới bội số của số này sau đường dẫn.
    static let stringAreaAlignment = 8

    public static func parse(_ buffer: [UInt8], maxArgs: Int = 2, maxLen: Int = 1024) -> (execPath: String?, argv: [String]) {
        let headerSize = MemoryLayout<Int32>.size
        guard buffer.count >= headerSize, maxLen > 0 else { return (nil, []) }
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = headerSize

        /// Đọc một chuỗi kết thúc bằng NUL từ `index`. Không thấy NUL trước hết bộ đệm (bộ đệm cụt) thì nil.
        func nextString() -> String? {
            let start = index
            while index < buffer.count && buffer[index] != 0 { index += 1 }
            guard index < buffer.count else { return nil }
            let end = min(index, start + maxLen)
            index += 1
            return String(decoding: buffer[start..<end], as: UTF8.self)
        }

        guard let execPath = nextString() else { return (nil, []) }
        // NUL đệm chỉ nằm trong phạm vi căn lề, tính từ đầu vùng chuỗi (ngay sau argc).
        while (index - headerSize) % stringAreaAlignment != 0 && index < buffer.count && buffer[index] == 0 {
            index += 1
        }

        var argv: [String] = []
        let count = min(Int(max(argc, 0)), max(maxArgs, 0))
        while argv.count < count, let arg = nextString() {
            argv.append(arg)
        }
        return (execPath, argv)
    }
}

/// Đọc tiêu đề cửa sổ Terminal.app: `<thư mục> — <tiêu đề OSC nếu có> — <tiến trình kèm tham số> — <cột×dòng>`.
public enum TerminalTitle {
    static let separator = " — "  // em dash U+2014, có khoảng trắng hai bên
    /// Shell đăng nhập hiện trong tiêu đề với "-" ở đầu ("-zsh").
    static let loginShells: Set<String> = ["zsh", "bash", "sh", "fish", "tcsh", "csh", "ksh", "dash"]

    /// Phần "tiến trình đang chạy". Terminal tự ghi phần này ngay trước kích thước, còn tiêu đề OSC
    /// (chương trình bất kỳ đặt được) nằm ở giữa, nên đọc từ cuối. Không có kích thước thì lấy thành phần cuối.
    public static func processPart(_ title: String) -> String? {
        let parts = title.components(separatedBy: separator)
        guard parts.count >= 2 else { return nil }
        let last = parts[parts.count - 1].trimmingCharacters(in: .whitespaces)
        let part = isSize(last) ? parts[parts.count - 2] : last
        let trimmed = part.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// `120×30` (dấu nhân U+00D7).
    static func isSize(_ s: String) -> Bool {
        let sides = s.split(separator: "×", omittingEmptySubsequences: false)
        guard sides.count == 2 else { return false }
        return sides.allSatisfy { side in !side.isEmpty && side.unicodeScalars.allSatisfy { ("0"..."9").contains($0) } }
    }

    /// Tên chương trình trong phần tiến trình. Terminal nối chuỗi tiến trình bằng " ▸ " (`opencode ▸ opencode`);
    /// mỗi phần lấy từ đầu, bỏ thư mục, giữ nguyên hoa thường để so y hệt với tên tiến trình thật.
    /// Chỉ gỡ "-" của shell đăng nhập ("-zsh" → "zsh"); từ khác giữ nguyên dấu "-".
    public static func programs(_ process: String) -> [String] {
        process.components(separatedBy: " ▸ ").compactMap { part in
            guard let first = part.split(whereSeparator: { $0 == " " || $0 == "\t" }).first else { return nil }
            var name = first.split(separator: "/").last.map(String.init) ?? ""
            if name.hasPrefix("-"), loginShells.contains(String(name.dropFirst())) { name.removeFirst() }
            return name.isEmpty ? nil : name
        }
    }
}

/// Nhận ra agent CLI theo tên chương trình. Khớp nguyên tên ("claudette" không phải claude).
public enum AgentCLI {
    public static let names: Set<String> = [
        "claude", "opencode", "codex", "gemini", "qwen", "aider", "amp", "cursor-agent", "crush", "droid", "kimi",
    ]
    static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3"]
    static let scriptExtensions = [".js", ".mjs", ".cjs", ".exe", ".py"]
    /// Gói npm có tệp chạy không mang tên agent (vd `@anthropic-ai/claude-code/cli.js`).
    static let packagePaths = ["@openai/codex", "@google/gemini-cli", "@anthropic-ai/claude-code", "opencode-ai"]

    /// Tên gốc của một đường dẫn: bỏ thư mục, chữ thường. Không gỡ "-" ở đầu ("-zsh" không phải "zsh" ở đây).
    static func baseName(_ word: Substring) -> String {
        (word.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? "").lowercased()
    }

    static func scriptName(_ word: Substring) -> String {
        var name = baseName(word)
        if let ext = scriptExtensions.first(where: { name.hasSuffix($0) }) { name.removeLast(ext.count) }
        return name
    }

    public static func isInterpreter(_ name: String) -> Bool {
        interpreters.contains(name) || name.hasPrefix("python3.")
    }

    static func inPackage(_ path: String) -> Bool {
        packagePaths.contains(where: { path.contains("node_modules/\($0)/") })
    }

    /// Tiến trình có phải agent không, theo đường dẫn chương trình và argv[0]. Với trình thông dịch, xét thêm
    /// tham số đầu tiên không bắt đầu bằng "-" trong phần argv đã đọc (`node --claude` không phải claude).
    public static func matches(execPath: String?, argv: [String]) -> Bool {
        var paths: [String] = []
        if let execPath { paths.append(execPath) }
        if let first = argv.first { paths.append(first) }
        for path in paths where names.contains(baseName(Substring(path))) || inPackage(path) { return true }

        guard paths.contains(where: { isInterpreter(baseName(Substring($0))) }),
              let script = argv.dropFirst().first(where: { !$0.hasPrefix("-") }) else { return false }
        return names.contains(scriptName(Substring(script))) || inPackage(script)
    }
}

/// Quyết định cửa sổ Terminal đang focus là agent hay shell.
public enum TerminalFocus {
    public enum Kind: Equatable, Sendable { case agent, shell }

    /// Một tty con cháu của Terminal (một tab).
    public struct TTY: Equatable, Sendable {
        /// Có tiến trình nền là agent.
        public var isAgent: Bool
        /// Tên các tiến trình nền: p_comm, và tên gốc argv[0] khi đã đọc. Giữ nguyên hoa thường.
        public var fgComms: Set<String>

        public init(isAgent: Bool, fgComms: Set<String> = []) {
            self.isAgent = isAgent
            self.fgComms = fgComms
        }
    }

    /// - Không tty nào chạy agent: shell. Tiêu đề không bao giờ tự tạo ra "agent": chương trình bất kỳ đặt được
    ///   tiêu đề giả "✳ claude" (TM-14).
    /// - Mọi tty đều chạy agent: agent, không cần tiêu đề.
    /// - Lẫn lộn: tên chương trình trong tiêu đề chỉ được tin khi trùng y hệt tên một tiến trình nền thật.
    ///   Trùng tty agent mà không trùng tty nào khác: agent. Còn lại (trùng tty shell, trùng cả hai, không trùng gì,
    ///   không đọc được tiêu đề): shell, để không thêm dấu vào lệnh.
    public static func decide(ttys: [TTY], titleProcess: String?) -> Kind {
        guard ttys.contains(where: { $0.isAgent }) else { return .shell }
        if ttys.allSatisfy({ $0.isAgent }) { return .agent }
        guard let titleProcess else { return .shell }
        let words = Set(TerminalTitle.programs(titleProcess))
        var agentHit = false, shellHit = false
        for tty in ttys where !tty.fgComms.isDisjoint(with: words) {
            if tty.isAgent { agentHit = true } else { shellHit = true }
        }
        return agentHit && !shellHit ? .agent : .shell
    }

    /// Kết quả một lần dò, để lần sau so.
    public struct Snapshot: Equatable, Sendable {
        public let terminalPID: Int32
        /// tty → có agent không.
        public let kinds: [Int32: Bool]
        /// tty shell → số băm tên các tiến trình nền: tab shell vừa chạy lệnh khác (vim…) thì không còn khớp.
        /// Chỉ giữ số băm, không giữ chuỗi (TM-13). Tty agent không có mục: agent chạy công cụ (git, rg…) là đổi
        /// tiến trình nền liên tục, đúng lúc Terminal bận, mà tty đó vẫn là agent.
        public let shellFingerprints: [Int32: Int]
        public let kind: Kind

        public init(terminalPID: Int32, kinds: [Int32: Bool], shellFingerprints: [Int32: Int] = [:], kind: Kind) {
            self.terminalPID = terminalPID
            self.kinds = kinds
            self.shellFingerprints = shellFingerprints
            self.kind = kind
        }

        /// Có cả tty agent lẫn tty shell: phải đọc tiêu đề mới biết cửa sổ đang focus là gì.
        public var isMixed: Bool { kinds.values.contains(true) && kinds.values.contains(false) }
    }

    static func shellFingerprints(_ ttys: [Int32: TTY]) -> [Int32: Int] {
        ttys.filter { !$0.value.isAgent }.mapValues { $0.fgComms.hashValue }
    }

    /// Như `decide(ttys:titleProcess:)`, thêm một chốt: Terminal bận thì đọc tiêu đề (AX) hay quá giờ. Ở ca lẫn lộn
    /// mà không đọc được tiêu đề, nếu focus không thể đã đổi (`focusMayHaveMoved` false), các tty và loại của chúng
    /// y như lần dò trước của cùng tiến trình Terminal, và tiến trình nền các tab shell không đổi, thì giữ kết quả
    /// trước, để ngữ cảnh không lật qua lật lại và cắt chữ đang gõ. Ngược lại thì shell: vừa click hay ⌘} sang tab
    /// shell mà giữ "agent" là thêm dấu vào lệnh (TM-14).
    public static func decide(terminalPID: Int32, ttys: [Int32: TTY], titleProcess: String?, previous: Snapshot?,
                              focusMayHaveMoved: Bool) -> Snapshot {
        let current = Snapshot(terminalPID: terminalPID, kinds: ttys.mapValues { $0.isAgent },
                               shellFingerprints: shellFingerprints(ttys), kind: .shell)
        if current.isMixed, titleProcess == nil, !focusMayHaveMoved, let previous, previous.terminalPID == terminalPID,
           previous.kinds == current.kinds, previous.shellFingerprints == current.shellFingerprints {
            return previous
        }
        return Snapshot(terminalPID: terminalPID, kinds: current.kinds, shellFingerprints: current.shellFingerprints,
                        kind: decide(ttys: Array(ttys.values), titleProcess: titleProcess))
    }

    /// Một lần dò đầy đủ, qua chốt `gate` (TM-14). `title`: tiêu đề thô của cửa sổ đang focus (nil: không đọc, hay AX
    /// quá giờ). `probeStart`: lúc lần dò bắt đầu, cùng đồng hồ với `FocusGate.focusMoved(at:)`.
    /// - Lần dò bắt đầu chưa đủ `FocusGate.settle` sau sự kiện đổi focus cuối: bỏ tiêu đề (có thể là của tab cũ), nên
    ///   ca lẫn lộn ra shell, không giữ kết quả trước, và cờ không được xoá.
    /// - Đọc được tiêu đề (dù bị bỏ hay không tách được phần tiến trình): AX vẫn trả lời, không phải Terminal bận, nên
    ///   không giữ kết quả trước mà tính lại.
    /// - Mọi tty đều agent, hay không tty nào agent: như `decide(ttys:titleProcess:)`, không cần tiêu đề.
    /// - `mouseDown`: lúc dò còn nút chuột đang nhấn (kéo tab, nhấn giữ menu Window). Terminal có thể chỉ đổi tab
    ///   lúc nhả chuột, nên tiêu đề lúc này không được tin, ca lẫn lộn ra shell (không giữ kết quả trước), và cờ
    ///   không được xoá.
    public static func decide(terminalPID: Int32, ttys: [Int32: TTY], title: String?, previous: Snapshot?,
                              gate: inout FocusGate, probeStart: TimeInterval, mouseDown: Bool = false) -> Snapshot {
        let trusted = gate.trustsTitle(probeStart: probeStart, mouseDown: mouseDown)
        let process = trusted ? title.flatMap(TerminalTitle.processPart) : nil
        let snapshot = decide(terminalPID: terminalPID, ttys: ttys, titleProcess: process, previous: previous,
                              focusMayHaveMoved: gate.mayHaveMoved || title != nil || mouseDown)
        gate.probeFinished(startedAt: probeStart, titleRead: title != nil, mouseDown: mouseDown)
        return snapshot
    }
}

/// Chốt "có tin tiêu đề cửa sổ không" sau một sự kiện có thể đổi cửa sổ hay tab đang focus (nhấn hay nhả chuột, đổi
/// app, đổi Space, ⌘} ⌃Tab…).
/// Terminal bận có thể chưa kịp đổi tab (có khi chỉ đổi lúc nhả chuột): lần dò ngay sau sự kiện vẫn đọc ra tiêu đề tab
/// cũ, tiêu đề đó không nil nên không thể dùng cờ để bắt (TM-14). Logic thuần: thời điểm do bên gọi đưa vào.
public struct FocusGate: Equatable, Sendable {
    /// Sau sự kiện đổi focus, tiêu đề đọc ở lần dò bắt đầu sớm hơn chừng này không được tin.
    public static let settle: TimeInterval = 0.3

    /// Có sự kiện đổi focus mà chưa có lần dò nào (bắt đầu sau `lastMove + settle`) đọc được tiêu đề.
    /// Còn cờ thì đọc tiêu đề quá giờ ở ca lẫn lộn ra shell, không giữ "agent" của tab trước.
    public private(set) var mayHaveMoved = false
    /// Lúc sự kiện đổi focus gần nhất.
    public private(set) var lastMove: TimeInterval = -.infinity

    public init() {}

    public mutating func focusMoved(at time: TimeInterval) {
        mayHaveMoved = true
        lastMove = max(lastMove, time)
    }

    /// Tiêu đề đọc ở lần dò bắt đầu lúc `probeStart` có được tin không. `mouseDown`: lúc dò còn nút chuột đang nhấn
    /// (bên gọi đọc trạng thái chuột thật); khi đó không tin, dù đã quá `settle` từ lúc nhấn.
    public func trustsTitle(probeStart: TimeInterval, mouseDown: Bool = false) -> Bool {
        !mouseDown && (!mayHaveMoved || probeStart >= lastMove + Self.settle)
    }

    /// Cờ chỉ được xoá bởi lần dò bắt đầu sau `lastMove + settle`, đọc được tiêu đề, và lúc dò không còn nút chuột nào
    /// đang nhấn: nhấn giữ lâu hơn `settle` rồi mới nhả thì lần dò giữa chừng đọc tiêu đề tab cũ.
    public mutating func probeFinished(startedAt probeStart: TimeInterval, titleRead: Bool, mouseDown: Bool = false) {
        if titleRead && !mouseDown && probeStart >= lastMove + Self.settle { mayHaveMoved = false }
    }
}

/// Đếm lần dò lại sau lần dò settle mà cờ `FocusGate.mayHaveMoved` vẫn còn (AX quá giờ, chuột còn nhấn): dò lại sau
/// `interval`, tối đa `maxRetries` lần; sự kiện đổi focus mới đặt lại từ đầu (`reset`). Hết lượt thì chờ timer 1 s
/// hay sự kiện kế tiếp (nhả chuột cũng là một sự kiện). Logic thuần, bên gọi giữ timer.
public struct SettleRetry: Equatable, Sendable {
    public static let interval: TimeInterval = 0.25
    public static let maxRetries = 4

    /// Số lần dò lại đã hẹn kể từ sự kiện đổi focus cuối.
    public private(set) var count = 0

    public init() {}

    public mutating func reset() { count = 0 }

    /// Gọi sau mỗi lần dò settle (cả lần dò lại). Trả độ trễ tới lần dò lại kế tiếp, hay nil nếu không dò lại:
    /// cờ đã xoá, hay đã đủ `maxRetries` lần.
    public mutating func next(flagStillSet: Bool) -> TimeInterval? {
        guard flagStillSet, count < Self.maxRetries else { return nil }
        count += 1
        return Self.interval
    }
}

/// Phím tắt có thể đổi cửa sổ, tab hay Space đang focus. Xét theo mã phím (vị trí trên bàn phím ANSI, không theo
/// ký tự), ⇧ không đổi gì (⌘{ là ⌘⇧[, ⌃⇧Tab là ⌃Tab). Phím ⌘/⌃ khác (⌘V, ⌃A, ⌃R…) không đặt cờ: chúng không đổi
/// tab, mà đặt cờ thì ngữ cảnh rớt sang shell giữa lúc gõ khi Terminal bận.
public enum FocusKeys {
    /// ⌘ với: `[` 33, `]` 30 (kèm ⇧ là `{` `}`), số 1–9, W 13, N 45, T 17, backtick 50 (⌘`), M 46 (thu nhỏ cửa sổ,
    /// focus sang cửa sổ khác), `\` 42 (⇧⌘\: xem mọi tab, chọn tab khác).
    static let commandKeys = digitKeys.union([33, 30, 13, 45, 17, 50, 46, 42])
    /// ⌃ với: Tab 48 (⌃Tab, ⌃⇧Tab), mũi tên ← 123 → 124 ↓ 125 ↑ 126 (đổi Space, Mission Control), số 1–9 (đổi Space).
    static let controlKeys = digitKeys.union([48, 123, 124, 125, 126])
    /// Số 1–9 hàng trên: 18 19 20 21 23 22 26 28 25 (mã không theo thứ tự).
    static let digitKeys: Set<UInt16> = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    /// Không cần phím bổ trợ: F3 99, Mission Control 160 (phím F3 có hình Mission Control của bàn phím Apple),
    /// nếu sự kiện tới được tap.
    static let plainKeys: Set<UInt16> = [99, 160]

    public static func mayMoveFocus(keyCode: UInt16, command: Bool, control: Bool) -> Bool {
        if plainKeys.contains(keyCode) { return true }
        if command && commandKeys.contains(keyCode) { return true }
        if control && controlKeys.contains(keyCode) { return true }
        return false
    }
}
