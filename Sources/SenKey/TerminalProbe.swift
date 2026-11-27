import ApplicationServices
import Darwin

/// Đoán cửa sổ Terminal.app đang focus chạy agent CLI hay đang ở dấu nhắc shell. Chạy trên `contextQueue`
/// của KeyboardHook (không bao giờ trên luồng bắt phím). Chỉ dùng quyền Trợ năng sẵn có và danh sách tiến trình.
///
/// Riêng tư (TM-13): argv của tiến trình khác có thể chứa token. Chỉ đọc tiến trình nền cùng uid trong các tty
/// thuộc Terminal; chỉ lấy argv[0] (thêm argv[1] khi chương trình là trình thông dịch như node, python);
/// không phân tích biến môi trường; chuỗi chỉ dùng để so rồi bỏ, bộ đệm được xoá về 0 ngay; không ghi gì vào Log.
enum TerminalProbe {
    /// Trần bộ đệm `KERN_PROCARGS2`. Tiến trình có vùng tham số lớn hơn thì coi như không đọc được (không phải agent):
    /// bộ đệm thiếu thì sysctl vẫn thành công nhưng trả phần ĐUÔI (đo trên macOS 27: argv 350 KB, bộ đệm 256 KB).
    private static let maxArgsBuffer = 256 * 1024

    /// Các tty của Terminal, và tiêu đề thô của cửa sổ đang focus (nil: không cần, hay không đọc được).
    /// Chỉ đọc; quyết định agent hay shell là `TerminalFocus.decide(…gate:probeStart:)`, chạy dưới khoá của chốt
    /// `FocusGate` để sự kiện đổi focus tới giữa lúc đang đọc AX cũng được tính. nil: không đọc được danh sách tiến trình.
    static func read(terminalPID: pid_t) -> (ttys: [Int32: TerminalFocus.TTY], title: String?)? {
        guard let ttys = scanTTYs(terminalPID: terminalPID) else { return nil }
        // Không tty nào chạy agent, hay tty nào cũng chạy: không cần tiêu đề, khỏi gọi AX.
        let needsTitle = ttys.values.contains { $0.isAgent } && ttys.values.contains { !$0.isAgent }
        return (ttys, needsTitle ? focusedWindowTitle(pid: terminalPID) : nil)
    }

    /// Các tty con cháu của Terminal (khoá: số thiết bị tty). nil: không đọc được danh sách tiến trình.
    static func scanTTYs(terminalPID: pid_t) -> [Int32: TerminalFocus.TTY]? {
        guard let procs = allProcesses() else { return nil }

        var children: [pid_t: [Int]] = [:]
        for (i, p) in procs.enumerated() {
            children[p.kp_eproc.e_ppid, default: []].append(i)
        }
        var descendants: [Int] = []
        var stack = children[terminalPID] ?? []
        var seen = Set<pid_t>()
        while let i = stack.popLast() {
            let pid = procs[i].kp_proc.p_pid
            guard pid != terminalPID, seen.insert(pid).inserted else { continue }
            descendants.append(i)
            stack.append(contentsOf: children[pid] ?? [])
        }

        var ttys: [Int32: TerminalFocus.TTY] = [:]
        let uid = getuid()
        for i in descendants {
            let e = procs[i].kp_eproc
            guard e.e_tdev != -1 else { continue }  // NODEV: không có tty
            var tty = ttys[e.e_tdev] ?? TerminalFocus.TTY(isAgent: false)
            defer { ttys[e.e_tdev] = tty }
            // Tiến trình nền của tty: nằm trong nhóm tiến trình đang giữ tty. p_comm ai cũng thấy (như `ps`),
            // nên ghi cả tiến trình khác uid: tên tiến trình nền của tab shell càng đủ, tiêu đề càng khó giả.
            guard e.e_pgid == e.e_tpgid else { continue }
            let comm = command(procs[i])
            if !comm.isEmpty { tty.fgComms.insert(comm) }
            guard !tty.isAgent, e.e_ucred.cr_uid == uid, e.e_pcred.p_ruid == uid else { continue }
            let result = classify(pid: procs[i].kp_proc.p_pid, comm: comm)
            if let argv0 = result.argv0Name, !argv0.isEmpty { tty.fgComms.insert(argv0) }
            if result.isAgent { tty.isAgent = true }
        }
        return ttys
    }

    /// p_comm là tên agent thì xong. Không thì đọc argv: trình thông dịch (node, python…) thì argv[0..1], vì tên
    /// thật nằm ở script; chương trình khác thì argv[0], vì claude cài bằng trình cài native là symlink
    /// `~/.local/bin/claude` → `versions/2.1.x` nên p_comm là số phiên bản.
    private static func classify(pid: pid_t, comm: String) -> (isAgent: Bool, argv0Name: String?) {
        let name = comm.lowercased()
        if AgentCLI.names.contains(name) { return (true, nil) }
        guard let args = readArgs(pid: pid, maxArgs: AgentCLI.isInterpreter(name) ? 2 : 1) else { return (false, nil) }
        let argv0Name = args.argv.first.flatMap { $0.split(separator: "/").last.map(String.init) }
        return (AgentCLI.matches(execPath: args.execPath, argv: args.argv), argv0Name)
    }

    /// Tên chương trình (p_comm, tối đa 16 byte).
    private static func command(_ p: kinfo_proc) -> String {
        var comm = p.kp_proc.p_comm
        return withUnsafeBytes(of: &comm) { raw in
            let bytes = raw.prefix(while: { $0 != 0 })
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    private static func allProcesses() -> [kinfo_proc]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        let stride = MemoryLayout<kinfo_proc>.stride
        for _ in 0..<4 {
            var size = 0
            guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
            size += size / 8 + 16 * stride  // tiến trình mới có thể sinh ra giữa hai lần gọi
            var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / stride)
            let result = procs.withUnsafeMutableBytes { raw -> Int32 in
                sysctl(&mib, u_int(mib.count), raw.baseAddress, &size, nil, 0)
            }
            if result == 0 { return Array(procs.prefix(size / stride)) }
            if errno != ENOMEM { return nil }
        }
        return nil
    }

    /// Đọc `KERN_PROCARGS2` rồi tách tối đa `maxArgs` chuỗi argv. nil: không đọc được, quá trần hay bị cắt.
    private static func readArgs(pid: pid_t, maxArgs: Int) -> (execPath: String?, argv: [String])? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        // Hỏi kích thước trước (oldp = nil): nhân trả đúng số byte sẽ chép.
        var needed = 0
        guard sysctl(&mib, 3, nil, &needed, nil, 0) == 0, needed > 0, needed <= maxArgsBuffer else { return nil }

        // Dư một byte: đọc đủ thì size < buffer.count. size bằng buffer.count là vùng tham số đã lớn lên giữa hai
        // lần gọi (tiến trình vừa exec) và nhân chỉ chép phần đuôi: bỏ, không parse.
        var size = needed + 1
        var buffer = [UInt8](repeating: 0, count: size)
        defer {
            // Bộ đệm còn biến môi trường của tiến trình kia: xoá trước khi trả bộ nhớ.
            buffer.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress { memset_s(base, raw.count, 0, raw.count) }
            }
        }
        let ok = buffer.withUnsafeMutableBytes { raw in
            sysctl(&mib, 3, raw.baseAddress, &size, nil, 0) == 0
        }
        guard ok, size > 0, size < buffer.count else { return nil }
        buffer.removeLast(buffer.count - size)  // phần bỏ đi chưa được ghi; không chép bộ đệm ra mảng khác
        return ProcArgs.parse(buffer, maxArgs: maxArgs)
    }

    /// Tiêu đề cửa sổ Terminal đang focus (AX), chờ tối đa 0,1 s. nil nếu không đọc được.
    private static func focusedWindowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let element = window as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.1)
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title) == .success else { return nil }
        return title as? String
    }
}
