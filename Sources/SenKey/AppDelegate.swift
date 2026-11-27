import AppKit
import Combine
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private lazy var hook = KeyboardHook(config: settings.hookConfig())
    private var statusItem: NSStatusItem!
    private var cancellables = Set<AnyCancellable>()
    private var permissionTimer: Timer?
    private var updateTimer: Timer?
    private var accessibilityObserver: NSObjectProtocol?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private static let onboardedKey = "SenKey.onboarded.v1"

    /// Ứng dụng người dùng đang làm việc (không tính chính SenKey).
    private var targetApp: NSRunningApplication?
    /// Ngữ cảnh bộ bắt phím đang dùng (bundle ID, hay `AgentContext.id` khi ở agent CLI trong Terminal).
    private var hookContextID: String?
    /// Ngữ cảnh lúc mở menu: các mục trong menu áp dụng cho đúng ngữ cảnh người dùng đã thấy ở tiêu đề menu.
    private var menuContextID: String?

    /// Ngữ cảnh mà biểu tượng Vi/En và menu nói tới: agent CLI khi bộ bắt phím đang ở agent trong Terminal
    /// và Terminal vẫn là app đang làm việc; còn lại là app đang làm việc.
    private var effectiveContextID: String? {
        let app = targetApp?.bundleIdentifier
        if hookContextID == AgentContext.id && app == AgentContext.terminalBundleID { return AgentContext.id }
        return app
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        targetApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                if app.bundleIdentifier != Bundle.main.bundleIdentifier { self.targetApp = app }
                self.hook.frontmostChanged(to: app.bundleIdentifier, pid: app.processIdentifier)
                self.updateStatusIcon()
            }
            .store(in: &cancellables)
        // Đổi Space mà app frontmost không đổi (Terminal có cửa sổ ở cả hai Space): cửa sổ đang focus vẫn có thể khác.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in self?.hook.activeSpaceChanged() }
            .store(in: &cancellables)

        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                guard let self else { return }
                self.hook.update(config: self.settings.hookConfig())
                self.updateTypingSound()
                self.updateStatusIcon()
            }
            .store(in: &cancellables)
        updateTypingSound()

        // Cửa sổ của chính SenKey (Cài đặt, Hướng dẫn) luôn theo kiểu gõ mặc định. Bản cũ để phím tắt bấm
        // trong đó tắt tiếng Việt cho chính SenKey mà menu bar không báo; xoá cài đặt sinh ra từ lỗi đó.
        if let own = Bundle.main.bundleIdentifier, settings.rules[own] != nil {
            settings.rules.removeValue(forKey: own)
        }

        hook.onContextChange = { [weak self] id in
            guard let self else { return }
            self.hookContextID = id
            self.updateStatusIcon()
        }
        hook.onToggle = { [weak self] bundleID in
            guard let self else { return }
            // Phím tắt bấm trong cửa sổ SenKey áp dụng cho app đang làm việc, đúng như biểu tượng Vi/En.
            // Bấm trong agent CLI thì bundleID là AgentContext.id: đổi luật của agent, không đổi luật Terminal.
            let own = bundleID != nil && bundleID == Bundle.main.bundleIdentifier
            let id = own ? self.targetApp?.bundleIdentifier : bundleID ?? self.targetApp?.bundleIdentifier
            guard let id else { return }
            self.settings.toggle(for: id, name: Self.appName(for: id))
            NSSound(named: "Tink")?.play()
        }

        Log.add("Mở SenKey \(Updater.shared.currentVersion)")
        startHookOrWaitForPermission()
        updateStatusIcon()
        if !AXIsProcessTrusted() || !UserDefaults.standard.bool(forKey: Self.onboardedKey) {
            showOnboarding()
        }
        scheduleUpdateChecks()
    }

    private func updateTypingSound() {
        TypingSound.shared.configure(enabled: settings.typingSound, volume: settings.typingSoundVolume)
    }

    /// Kiểm tra bản mới tối đa một lần mỗi ngày: lúc mở app (trễ một chút) và mỗi 6 giờ hỏi lại xem đã tới hạn chưa.
    private func scheduleUpdateChecks() {
        let check = { [weak self] in
            guard let self, self.settings.autoCheckUpdates else { return }
            Updater.shared.checkIfDue()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: check)
        let timer = Timer(timeInterval: 6 * 3600, repeats: true) { _ in check() }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        updateTimer = timer
    }

    // MARK: - Quyền Trợ năng

    private func startHookOrWaitForPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        permissionTimer?.invalidate()
        // Kiểm tra quyền mỗi giây (AXIsProcessTrusted chỉ tốn vài µs), có dung sai để macOS gộp lần thức dậy.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkPermission()
        }
        timer.tolerance = 0.3
        // .common: vẫn chạy khi menu trên menu bar đang mở (run loop ở chế độ event tracking),
        // nếu không, mất quyền đúng lúc mở menu thì tap không được gỡ.
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
        if accessibilityObserver == nil {
            // Hệ thống phát thông báo này khi quyền Trợ năng thay đổi → phản ứng tức thì.
            accessibilityObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
            ) { [weak self] _ in
                self?.checkPermission()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.checkPermission() }
            }
        }
        checkPermission()
    }

    /// Chạy liên tục: bị tắt quyền Trợ năng → gỡ tap NGAY (tap còn đứng chặn luồng phím khi mất quyền
    /// có thể làm treo cả hệ thống). Được cấp lại → chờ một chút cho TCC ổn định rồi mới bật tap.
    private var trustedSince: Date?

    private func checkPermission() {
        if onboardingWindow?.isVisible == true { onboardingModel?.refresh() }
        if AXIsProcessTrusted() {
            if trustedSince == nil { trustedSince = Date() }
            if !hook.isInstalled, Date().timeIntervalSince(trustedSince!) >= 1.5 {
                let started = hook.start()
                Log.add(started ? "Có quyền Trợ năng, bật bộ bắt phím" : "Có quyền Trợ năng nhưng không tạo được bộ bắt phím")
                updateStatusIcon()
            }
        } else {
            trustedSince = nil
            if hook.isInstalled {
                hook.stop()
                Log.add("Mất quyền Trợ năng, gỡ bộ bắt phím")
                updateStatusIcon()
            }
        }
    }

    // MARK: - Menu bar

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let text: String
        if !hook.isInstalled {
            text = "⚠︎"
        } else {
            text = settings.method(for: effectiveContextID) == nil ? "En" : "Vi"
        }
        button.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .bold),
        ])
        button.toolTip = "SenKey"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !hook.isInstalled {
            menu.addItem(item("⚠︎ Cần cấp quyền Trợ năng — nhấn để xem hướng dẫn", #selector(showOnboarding)))
            menu.addItem(.separator())
        }

        menuContextID = effectiveContextID
        if let app = targetApp, let id = menuContextID {
            let name = id == AgentContext.id ? AgentContext.displayName : app.localizedName ?? id
            let method = settings.method(for: id)
            let header = NSMenuItem(title: "\(name): \(method.map { "Tiếng Việt – \($0.displayName)" } ?? "Tiếng Anh")",
                                    action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)

            let toggle = item(method == nil ? "Bật tiếng Việt cho \(name)" : "Tắt tiếng Việt cho \(name)",
                              #selector(toggleCurrentApp))
            toggle.toolTip = "Phím tắt: \(settings.hotkeyDisplayName)"
            menu.addItem(toggle)

            let modeMenu = NSMenu()
            let currentMode = settings.mode(for: id)
            for mode in AppMode.allCases {
                let m = item(mode.displayName, #selector(setAppMode(_:)))
                m.representedObject = mode.rawValue
                m.state = mode == currentMode ? .on : .off
                modeMenu.addItem(m)
            }
            let modeItem = NSMenuItem(title: "Kiểu gõ cho \(name)", action: nil, keyEquivalent: "")
            modeItem.submenu = modeMenu
            menu.addItem(modeItem)

            // Agent CLI nhận phím như Terminal: "Sửa gợi ý" theo luật của Terminal, không có mục riêng.
            if id != AgentContext.id {
                let fix = item("Sửa lỗi lặp chữ ở ô gợi ý (trình duyệt…)", #selector(toggleFixAutocomplete))
                fix.state = settings.fixAutocomplete(for: id) ? .on : .off
                menu.addItem(fix)
            }
            menu.addItem(.separator())
        }

        let defaultMenu = NSMenu()
        for choice in InputMethodChoice.allCases {
            let m = item(choice.displayName, #selector(setDefaultMethod(_:)))
            m.representedObject = choice.rawValue
            m.state = settings.defaultMethod == choice ? .on : .off
            defaultMenu.addItem(m)
        }
        let defaultItem = NSMenuItem(title: "Kiểu gõ mặc định", action: nil, keyEquivalent: "")
        defaultItem.submenu = defaultMenu
        menu.addItem(defaultItem)

        menu.addItem(checkbox("Bật tiếng Việt cho ứng dụng chưa cài đặt", settings.vietnameseByDefault,
                              #selector(toggleVietnameseByDefault)))
        menu.addItem(checkbox("Đặt dấu kiểu mới (hoà, thuỷ)", settings.modernToneStyle, #selector(toggleToneStyle)))
        menu.addItem(checkbox("Tự khôi phục từ tiếng Anh", settings.autoRestoreEnglish, #selector(toggleAutoRestore)))
        menu.addItem(checkbox("Tiếng máy đánh chữ", settings.typingSound, #selector(toggleTypingSound)))
        menu.addItem(.separator())
        menu.addItem(item("Cài đặt & danh sách ứng dụng…", #selector(openSettings), key: ","))
        menu.addItem(item("Hướng dẫn cài đặt…", #selector(showOnboarding)))
        menu.addItem(item("Kiểm tra bản mới…", #selector(checkForUpdates)))
        menu.addItem(item("Báo lỗi…", #selector(reportBug)))
        menu.addItem(item("Thoát SenKey", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let m = NSMenuItem(title: title, action: action, keyEquivalent: key)
        m.target = self
        return m
    }

    private func checkbox(_ title: String, _ on: Bool, _ action: Selector) -> NSMenuItem {
        let m = item(title, action)
        m.state = on ? .on : .off
        return m
    }

    static func appName(for bundleID: String) -> String {
        if bundleID == AgentContext.id { return AgentContext.displayName }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let name = app.localizedName { return name }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    // MARK: - Hành động

    @objc private func toggleCurrentApp() {
        guard let id = menuContextID else { return }
        settings.toggle(for: id, name: Self.appName(for: id))
    }

    @objc private func setAppMode(_ sender: NSMenuItem) {
        guard let id = menuContextID,
              let raw = sender.representedObject as? String, let mode = AppMode(rawValue: raw) else { return }
        settings.setMode(mode, for: id, name: Self.appName(for: id))
    }

    @objc private func toggleFixAutocomplete() {
        guard let id = menuContextID else { return }
        settings.setFixAutocomplete(!settings.fixAutocomplete(for: id), for: id, name: Self.appName(for: id))
    }

    @objc private func setDefaultMethod(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let c = InputMethodChoice(rawValue: raw) else { return }
        settings.defaultMethod = c
    }

    @objc private func toggleVietnameseByDefault() { settings.vietnameseByDefault.toggle() }
    @objc private func toggleToneStyle() { settings.modernToneStyle.toggle() }
    @objc private func toggleAutoRestore() { settings.autoRestoreEnglish.toggle() }
    @objc private func toggleTypingSound() { settings.typingSound.toggle() }
    @objc private func checkForUpdates() { Updater.shared.check(userInitiated: true) }
    @objc private func reportBug() { BugReport.open(settings: settings, hookInstalled: hook.isInstalled) }

    @objc private func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        startHookOrWaitForPermission()
    }

    // MARK: - Hướng dẫn lần đầu

    private var onboardingModel: OnboardingModel?

    @objc private func showOnboarding() {
        if onboardingWindow == nil {
            let model = OnboardingModel()
            model.onOpenAccessibility = { [weak self] in self?.openAccessibilitySettings() }
            model.onDone = { [weak self] in
                UserDefaults.standard.set(true, forKey: Self.onboardedKey)
                self?.onboardingWindow?.close()
            }
            let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                                  backing: .buffered, defer: false)
            window.title = "SenKey"
            window.contentViewController = NSHostingController(
                rootView: OnboardingView(model: model, loginItem: model.loginItem))
            window.isReleasedWhenClosed = false
            // Nổi trên Cài đặt hệ thống để người dùng vừa bật quyền vừa thấy hướng dẫn.
            window.level = .floating
            if let screen = NSScreen.main?.visibleFrame {
                window.setFrameTopLeftPoint(NSPoint(x: screen.maxX - window.frame.width - 24, y: screen.maxY - 24))
            }
            onboardingModel = model
            onboardingWindow = window
        }
        onboardingModel?.refresh()
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 620),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "SenKey – Cài đặt"
            let actions = SettingsActions(checkForUpdates: { [weak self] in self?.checkForUpdates() },
                                          reportBug: { [weak self] in self?.reportBug() })
            window.contentViewController = NSHostingController(
                rootView: SettingsView(settings: settings, loginItem: LoginItemModel(), actions: actions))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
