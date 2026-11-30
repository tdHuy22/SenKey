import AVFoundation

/// Tiếng máy đánh chữ khi gõ phím (bản thu CC0, xem README).
///
/// An toàn cho luồng bắt phím:
/// - `play(_:)` chỉ đẩy việc sang hàng đợi nối tiếp riêng (`queue.async`), không chờ, không khoá.
/// - Mọi trạng thái âm thanh chỉ được đọc/ghi trên `queue`.
/// - Lỗi âm thanh không bao giờ làm hỏng gõ phím: chỉ ghi một dòng nhật ký ngắn (không bao giờ ghi phím).
///
/// Tiết kiệm tài nguyên:
/// - Engine chỉ bật ở lần phát đầu; ngừng gõ `idleTimeout` giây thì tắt engine (giữ buffer).
/// - Tắt cài đặt thì tắt engine và nhả buffer.
/// - Chỉ nạp file nằm trong bundle của app, không nạp đường dẫn từ cài đặt.
///
/// Gõ nhanh không dính tiếng: mỗi bản thu đã bỏ đoạn trước cú gõ; phím cách nhau dưới `KeySoundTrim.fastGap` thì
/// phát bản ngắn (cắt trước tiếng nhả phím), xem `KeySoundTrim`.
final class TypingSound {
    /// Một bản thu ở hai độ dài: đủ (gõ chậm) và ngắn (gõ nhanh).
    private struct Voice {
        let full: AVAudioPCMBuffer
        let short: AVAudioPCMBuffer
    }

    static let shared = TypingSound()

    private static let playerCount = 12
    private static let idleTimeout: TimeInterval = 15
    private static let retryDelay: TimeInterval = 30
    private static let files: [(name: String, kind: KeySoundKind)] = [
        ("key1", .key), ("key2", .key), ("key3", .key),
        ("space", .space), ("return", .enter), ("backspace", .backspace),
    ]

    private let queue = DispatchQueue(label: "SenKey.TypingSound", qos: .userInitiated)

    // Chỉ dùng trên `queue`.
    private var enabled = false
    private var volume: Float = 0.6
    private var buffers: [KeySoundKind: [Voice]] = [:]
    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var configObserver: NSObjectProtocol?
    private var lastPlay = Date.distantPast
    private var idleCheckScheduled = false
    /// Sau một lần lỗi, chờ tới lúc này mới thử lại (tránh thử và ghi nhật ký ở mỗi phím).
    private var retryAfter = Date.distantPast

    private init() {}

    /// Gọi từ luồng chính khi cài đặt đổi và lúc khởi động.
    func configure(enabled: Bool, volume: Double) {
        let v = Float(min(max(volume, 0), 1))
        queue.async { [self] in
            self.volume = v
            engine?.mainMixerNode.outputVolume = v
            guard enabled != self.enabled else { return }
            self.enabled = enabled
            if !enabled {
                shutdown()
                buffers = [:]
                retryAfter = .distantPast
            }
        }
    }

    /// Gọi từ luồng bắt phím. Không chặn.
    func play(_ kind: KeySoundKind) {
        queue.async { [self] in playNow(kind) }
    }

    // MARK: - Trên `queue`

    private func playNow(_ kind: KeySoundKind) {
        guard enabled, Date() >= retryAfter else { return }
        guard startEngineIfNeeded(), !players.isEmpty,
              let choices = buffers[kind], let voice = choices.randomElement() else { return }
        let now = Date()
        let buffer = KeySoundTrim.useShort(kind, gap: now.timeIntervalSince(lastPlay)) ? voice.short : voice.full
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        // Lệch âm lượng nhẹ cho phím chữ để nghe không đều như máy.
        player.volume = kind == .key ? Float.random(in: 0.81...0.99) : 0.9
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
        lastPlay = now
        scheduleIdleCheck(after: Self.idleTimeout)
    }

    private func startEngineIfNeeded() -> Bool {
        if let engine, engine.isRunning { return true }
        if buffers.isEmpty && !loadBuffers() {
            fail("không nạp được file âm")
            return false
        }
        if engine == nil { build() }
        guard let engine else { return false }
        do {
            try engine.start()
            return true
        } catch {
            fail("không bật được âm thanh (mã \((error as NSError).code))")
            return false
        }
    }

    private func loadBuffers() -> Bool {
        var loaded: [KeySoundKind: [Voice]] = [:]
        for (name, kind) in Self.files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav"),
                  let file = try? AVAudioFile(forReading: url),
                  file.length > 0, file.length < 48_000 * 5,
                  let raw = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                             frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: raw)) != nil,
                  let channels = Self.samples(raw) else { continue }
            let rate = raw.format.sampleRate
            guard let full = Self.buffer(KeySoundTrim.trim(channels, sampleRate: rate, keep: nil), format: raw.format),
                  let short = Self.buffer(KeySoundTrim.trim(channels, sampleRate: rate, keep: KeySoundTrim.shortLength),
                                          format: raw.format) else { continue }
            loaded[kind, default: []].append(Voice(full: full, short: short))
        }
        // Mọi buffer phải cùng định dạng để nối chung các player node.
        let all = loaded.values.flatMap { $0.map(\.full) }
        guard loaded.count == KeySoundKind.allCases.count, let first = all.first?.format,
              all.allSatisfy({ $0.format == first }) else { return false }
        buffers = loaded
        return true
    }

    /// Mẫu float của từng kênh. processingFormat của AVAudioFile luôn là float không xen kênh.
    private static func samples(_ buffer: AVAudioPCMBuffer) -> [[Float]]? {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return nil }
        let n = Int(buffer.frameLength)
        return (0..<Int(buffer.format.channelCount)).map { Array(UnsafeBufferPointer(start: data[$0], count: n)) }
    }

    private static func buffer(_ channels: [[Float]], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard channels.count == Int(format.channelCount), let n = channels.first?.count, n > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)),
              let data = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(n)
        for (c, ch) in channels.enumerated() {
            ch.withUnsafeBufferPointer { data[c].update(from: $0.baseAddress!, count: n) }
        }
        return buffer
    }

    private func build() {
        guard let format = buffers.values.first?.first?.full.format else { return }
        let engine = AVAudioEngine()
        var players: [AVAudioPlayerNode] = []
        for _ in 0..<Self.playerCount {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        engine.mainMixerNode.outputVolume = volume
        engine.prepare()
        // Đổi thiết bị ra (cắm tai nghe, AirPods…): engine tự dừng; bỏ engine cũ, lần phát sau dựng lại.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self, weak engine] _ in
            guard let self else { return }
            self.queue.async {
                guard let engine, engine === self.engine else { return }
                Log.add("Tiếng gõ: thiết bị âm thanh đổi, dựng lại")
                self.shutdown()
            }
        }
        self.engine = engine
        self.players = players
        nextPlayer = 0
    }

    /// Tắt engine và gỡ player node; giữ buffer để bật lại nhanh.
    private func shutdown() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        for p in players { p.stop() }
        engine?.stop()
        if let engine { for p in players { engine.detach(p) } }
        players = []
        engine = nil
    }

    private func scheduleIdleCheck(after delay: TimeInterval) {
        guard !idleCheckScheduled else { return }
        idleCheckScheduled = true
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.idleCheckScheduled = false
            guard self.engine != nil else { return }
            let idle = Date().timeIntervalSince(self.lastPlay)
            if idle >= Self.idleTimeout {
                self.shutdown()
            } else {
                self.scheduleIdleCheck(after: Self.idleTimeout - idle)
            }
        }
    }

    private func fail(_ reason: String) {
        Log.add("Tiếng gõ: \(reason), thử lại sau \(Int(Self.retryDelay)) giây")
        shutdown()
        retryAfter = Date().addingTimeInterval(Self.retryDelay)
    }
}
