import UIKit

/// つないだキーボードのキー (HID の番号) を、VM のキーの名前にする
enum Keys {
    static let names: [Int: String] = {
        var m: [Int: String] = [:]
        for (i, c) in "abcdefghijklmnopqrstuvwxyz".enumerated() { m[4 + i] = String(c) }
        for (i, c) in "1234567890".enumerated() { m[30 + i] = String(c) }
        let rest = ["ret", "esc", "backspace", "tab", "spc", "minus", "equal", "bracket_left", "bracket_right", "backslash", "backslash",
                    "semicolon", "apostrophe", "grave_accent", "comma", "dot", "slash", "caps_lock"]
        for (i, k) in rest.enumerated() { m[40 + i] = k }
        for i in 1...12 { m[57 + i] = "f\(i)" }
        for (i, k) in ["insert", "home", "pgup", "delete", "end", "pgdn", "right", "left", "down", "up"].enumerated() { m[73 + i] = k }
        for (i, k) in ["kp_divide", "kp_multiply", "kp_subtract", "kp_add", "kp_enter"].enumerated() { m[84 + i] = k }
        for i in 1...9 { m[88 + i] = "kp_\(i)" }
        m[98] = "kp_0"; m[99] = "kp_decimal"; m[100] = "less"
        m[0x87] = "ro"; m[0x89] = "yen"; m[0x90] = "lang1"; m[0x91] = "lang2"
        for (i, k) in ["ctrl", "shift", "alt", "meta_l", "ctrl_r", "shift_r", "alt_r", "meta_r"].enumerated() { m[0xe0 + i] = k }
        return m
    }()
    static let modifiers: Set<String> = ["ctrl", "shift", "alt", "meta_l", "ctrl_r", "shift_r", "alt_r", "meta_r"]

    static func name(_ p: UIPress) -> String? { p.key.flatMap { names[$0.keyCode.rawValue] } }

    /// 画面のキーボードの1文字。⌘ などのボタンと組み合わせるときに使う
    static func forCharacter(_ s: String) -> String? {
        let marks = [" ": "spc", "-": "minus", "=": "equal", ",": "comma", ".": "dot", "/": "slash", ";": "semicolon", "'": "apostrophe",
                     "[": "bracket_left", "]": "bracket_right", "\\": "backslash", "`": "grave_accent", "\n": "ret"]
        if let k = marks[s] { return k }
        let l = s.lowercased()
        return l.count == 1 && l.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) } ? l : nil
    }
}

/// 画面のキーボードの受け口。見えない1文字をいつも入れておいて、消されたら Backspace とわかる
final class TypeView: UITextView, UITextViewDelegate {
    var onText: (String) -> Void = { _ in }
    var onDelete: () -> Void = {}
    var onPress: (UIPress, Bool) -> Bool = { _, _ in false }
    private let pad = "\u{200b}"

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        delegate = self
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        inlinePredictionType = .no
        alpha = 0.02
        accessibilityIdentifier = "type"
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        reset()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func reset() {
        text = pad
        selectedRange = NSRange(location: 1, length: 0)
    }

    func textViewDidChange(_ v: UITextView) {
        guard markedTextRange == nil else { return }    // 日本語の変換中
        let t = text ?? ""
        if t.isEmpty { onDelete() } else {
            let s = t.replacingOccurrences(of: pad, with: "")
            if !s.isEmpty { onText(s) }
        }
        reset()
    }

    private func pass(_ presses: Set<UIPress>, _ down: Bool) -> Set<UIPress> { presses.filter { !onPress($0, down) } }
    override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) { let r = pass(p, true); if !r.isEmpty { super.pressesBegan(r, with: e) } }
    override func pressesEnded(_ p: Set<UIPress>, with e: UIPressesEvent?) { let r = pass(p, false); if !r.isEmpty { super.pressesEnded(r, with: e) } }
    override func pressesCancelled(_ p: Set<UIPress>, with e: UIPressesEvent?) { let r = pass(p, false); if !r.isEmpty { super.pressesCancelled(r, with: e) } }
}
