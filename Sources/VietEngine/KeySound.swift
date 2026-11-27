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
