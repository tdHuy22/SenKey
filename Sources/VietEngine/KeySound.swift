import Foundation

/// Loại tiếng máy đánh chữ cho một lần nhấn phím.
public enum KeySoundKind: CaseIterable {
    case key, space, enter, backspace
}

/// Chọn tiếng gõ theo phím (logic thuần, test được không cần AppKit).
public enum KeySound {
    /// nil = không kêu: đang giữ ⌘ hay ⌃ (phím tắt), hoặc phím tự lặp khi giữ lâu.
    public static func kind(keyCode: UInt16, command: Bool, control: Bool, autorepeat: Bool) -> KeySoundKind? {
        if command || control || autorepeat { return nil }
        switch keyCode {
        case 49: return .space
        case 36, 76: return .enter          // Return, Enter bàn số
        case 51, 117: return .backspace     // Delete, Forward Delete
        default: return .key
        }
    }
}

/// Gọt bản thu tiếng gõ (logic thuần, test được).
///
/// Bản thu CC0 có ~30–40 ms tiếng ồn trước cú gõ và tiếng nhả phím ở ~120–150 ms sau cú gõ. Gõ nhanh (~100 ms
/// mỗi phím) thì tiếng nhả của phím trước rơi vào giữa các cú gõ, nghe dính thành một tràng. Nên:
/// - Luôn bỏ đoạn trước cú gõ (tiếng kêu đúng lúc nhấn, không trễ thêm 30–40 ms).
/// - Đang gõ nhanh thì dùng bản ngắn: chỉ giữ cú gõ, vuốt nhỏ dần rồi cắt trước tiếng nhả phím.
public enum KeySoundTrim {
    /// Khoảng cách giữa hai phím dưới mức này là đang gõ nhanh.
    public static let fastGap: Double = 0.2
    /// Bản ngắn: giữ chừng này giây sau cú gõ, đã gồm đoạn vuốt nhỏ dần `fadeOut`.
    public static let shortLength: Double = 0.09
    public static let fadeOut: Double = 0.025
    /// Giữ lại chút trước cú gõ (có vuốt to dần) để không cắt mất sườn lên của tiếng.
    public static let preRoll: Double = 0.003

    /// Dùng bản ngắn không. Enter (chuông) luôn kêu đủ.
    public static func useShort(_ kind: KeySoundKind, gap: Double) -> Bool {
        kind != .enter && gap < fastGap
    }

    /// Vị trí cú gõ: mẫu đầu tiên đạt 1/10 biên độ đỉnh (-20 dB) ở bất kỳ kênh nào. nil nếu im lặng.
    public static func onset(_ channels: [[Float]]) -> Int? {
        let peak = channels.map { $0.reduce(0) { max($0, abs($1)) } }.max() ?? 0
        guard peak > 0 else { return nil }
        let threshold = peak * 0.1
        return channels.compactMap { $0.firstIndex { abs($0) >= threshold } }.min()
    }

    /// Bỏ đoạn trước cú gõ; `keep` (giây, nil = giữ hết) giới hạn độ dài tính từ cú gõ, cuối có vuốt nhỏ dần.
    /// Mọi kênh cắt cùng chỗ. Im lặng hoặc rỗng thì trả nguyên.
    public static func trim(_ channels: [[Float]], sampleRate: Double, keep: Double?) -> [[Float]] {
        guard let first = channels.first, !first.isEmpty, sampleRate > 0,
              channels.allSatisfy({ $0.count == first.count }), let hit = onset(channels) else { return channels }
        let pre = Int(preRoll * sampleRate)
        let start = max(0, hit - pre)
        var end = first.count
        if let keep { end = min(end, hit + max(1, Int(keep * sampleRate))) }
        let fadeIn = hit - start
        let fadeLen = keep == nil ? 0 : min(Int(fadeOut * sampleRate), end - hit)
        return channels.map { ch in
            var out = Array(ch[start..<end])
            for i in 0..<fadeIn { out[i] *= Float(i) / Float(fadeIn) }
            for i in 0..<fadeLen { out[out.count - 1 - i] *= Float(i) / Float(fadeLen) }
            return out
        }
    }
}
