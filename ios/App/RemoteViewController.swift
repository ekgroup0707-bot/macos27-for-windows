import UIKit

/// メインの画面: VM の画面と、下のボタン
final class RemoteViewController: UIViewController, ScreenViewDelegate {
    private let screen = ScreenView(), type = TypeView(), bar = UIStackView(), note = UILabel(), toastLabel = UILabel()
    private var wire: Wire?
    private var vm = "", mac = false
    private var mods: [String: Int] = [:]           // 1 は次の1回だけ、2 は押しっぱなし
    private var modButtons: [String: UIButton] = [:]
    private var heldForClick: [String] = []
    private var down: Set<String> = []
    private var kbdButton: UIButton!, modeButton: UIButton!, rightButton: UIButton!, fitButton: UIButton!
    private var waiting: CGPoint?, moveTimer: Timer?, lastMove = Date.distantPast
    private weak var help: MacHelpViewController?

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        screen.delegate = self
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.backgroundColor = UIColor(white: 0.11, alpha: 1)
        bar.spacing = 6
        note.numberOfLines = 0
        note.textAlignment = .center
        note.textColor = .white
        note.accessibilityIdentifier = "note"
        toastLabel.numberOfLines = 0
        toastLabel.textColor = .white
        toastLabel.backgroundColor = UIColor(white: 0.15, alpha: 0.95)
        toastLabel.textAlignment = .center
        toastLabel.layer.cornerRadius = 10
        toastLabel.clipsToBounds = true
        toastLabel.isHidden = true
        for v in [type, screen, note, toastLabel, scroll] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        bar.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(bar)
        let safe = view.safeAreaLayoutGuide
        let bottom = scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        NSLayoutConstraint.activate([
            screen.topAnchor.constraint(equalTo: safe.topAnchor), screen.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: safe.trailingAnchor), screen.bottomAnchor.constraint(equalTo: scroll.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            bottom, scroll.heightAnchor.constraint(equalToConstant: 52),
            bar.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
            bar.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
            bar.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 6),
            bar.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -6),
            bar.heightAnchor.constraint(equalToConstant: 40),
            type.topAnchor.constraint(equalTo: view.topAnchor), type.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            type.widthAnchor.constraint(equalToConstant: 4), type.heightAnchor.constraint(equalToConstant: 30),
            note.centerXAnchor.constraint(equalTo: screen.centerXAnchor), note.centerYAnchor.constraint(equalTo: screen.centerYAnchor),
            note.widthAnchor.constraint(lessThanOrEqualTo: screen.widthAnchor, multiplier: 0.8),
            toastLabel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16), toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.8),
        ])
        buildBar()
        screen.onRight = { [weak self] in self?.paint(self?.rightButton, $0) }
        screen.onZoom = { [weak self] in self?.fitButton.isHidden = !$0 }
        type.onText = { [weak self] in self?.typed($0) }
        type.onDelete = { [weak self] in self?.tap("backspace") }
        type.onPress = { [weak self] in self?.press($0, $1) ?? false }
        setTrackpad(UserDefaults.standard.bool(forKey: "trackpad"))
        showNote()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        if wire == nil {
            if let l = Link.load() { use(l) } else { scan() }
        }
    }

    // ---- つなぐ
    private func use(_ link: Link) {
        wire?.stop()
        let w = Wire(link)
        w.onOnline = { [weak self] _ in self?.vm = ""; self?.showNote() }
        w.onImage = { [weak self] in self?.screen.show($0) }
        w.onMessage = { [weak self] in self?.hear($0) }
        wire = w
        w.start()
        showNote()
    }

    func wake() { wire?.start() }
    func sleep() { letGo(); wire?.stop() }

    private func scan() {
        guard presentedViewController == nil else { return }
        let s = ScanViewController()
        s.canCancel = wire != nil
        s.onLink = { [weak self] l in
            l.save()
            self?.dismiss(animated: true)
            self?.use(l)
        }
        let n = UINavigationController(rootViewController: s)
        n.isModalInPresentation = !s.canCancel
        letGo()
        present(n, animated: true)
    }

    private func showNote() {
        let on = wire?.online ?? false
        note.text = wire == nil ? "" : !on ? "PC につないでる…\nPC の iPad-Remote.cmd が動いているか、同じ Wi-Fi かを確認して"
            : vm == "off" ? "macOS がまだ動いてない\nPC で Fast-macOS27.cmd を開いて" : vm == "paused" ? "macOS は一時停止中" : ""
        note.isHidden = note.text?.isEmpty ?? true
        UIApplication.shared.isIdleTimerDisabled = on && vm == "running"    // 見ている間は iPad を眠らせない
    }

    private func hear(_ m: [String: Any]) {
        let s = m["s"] as? String ?? ""
        switch m["t"] as? String {
        case "vm": vm = s; showNote()
        case "mac":
            let was = mac
            mac = m["on"] as? Bool ?? false
            if mac, !was, let h = help { h.dismiss(animated: true); toast("補助が入った。日本語とコピペが使える") }
        case "clip": UIPasteboard.general.string = s; toast("macOS の文字を iPad にコピーした")
        case "needmac": showMacHelp()
        case "macline": help?.line = s
        case "toast": toast(s)
        default: break
        }
    }

    private func send(_ m: [String: Any]) { wire?.send(m) }

    private func toast(_ s: String) {
        toastLabel.text = "  \(s)  "
        toastLabel.isHidden = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideToast), object: nil)
        perform(#selector(hideToast), with: nil, afterDelay: 3.5)
    }

    @objc private func hideToast() { toastLabel.isHidden = true }

    // ---- 下のボタン
    private func button(_ title: String, _ id: String, _ f: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.filled()
        c.title = title
        c.baseBackgroundColor = UIColor(white: 0.22, alpha: 1)
        c.baseForegroundColor = .white
        c.contentInsets = .init(top: 0, leading: 10, bottom: 0, trailing: 10)
        let b = UIButton(configuration: c, primaryAction: UIAction { _ in f() })
        b.accessibilityIdentifier = id
        b.setContentCompressionResistancePriority(.required, for: .horizontal)
        bar.addArrangedSubview(b)
        return b
    }

    private func paint(_ b: UIButton?, _ on: Bool, lock: Bool = false) {
        b?.configuration?.baseBackgroundColor = on ? .systemBlue : UIColor(white: 0.22, alpha: 1)
        b?.configuration?.background.strokeColor = lock ? .white : .clear
        b?.configuration?.background.strokeWidth = lock ? 2 : 0
    }

    private func buildBar() {
        kbdButton = button("⌨︎ キーボード", "kbd") { [weak self] in
            guard let self else { return }
            if self.type.isFirstResponder { self.becomeFirstResponder() } else { self.type.becomeFirstResponder() }
            self.paint(self.kbdButton, self.type.isFirstResponder)
        }
        modeButton = button("", "mode") { [weak self] in guard let self else { return }; self.setTrackpad(!self.screen.trackpad) }
        rightButton = button("右クリック", "right") { [weak self] in self?.screen.nextRight.toggle() }
        for (t, k) in [("⌘", "meta_l"), ("⌥", "alt"), ("⌃", "ctrl"), ("⇧", "shift")] {
            modButtons[k] = button(t, k) { [weak self] in
                guard let self else { return }
                self.mods[k] = ((self.mods[k] ?? 0) + 1) % 3
                self.paintMods()
            }
        }
        for (t, k) in [("esc", "esc"), ("tab", "tab"), ("英数", "lang2"), ("かな", "lang1"), ("←", "left"), ("↑", "up"), ("↓", "down"), ("→", "right")] {
            _ = button(t, "key-" + k) { [weak self] in self?.tap(k) }
        }
        _ = button("検索", "find") { [weak self] in self?.tap("spc", ["meta_l"]) }
        _ = button("切替", "switch") { [weak self] in self?.tap("tab", ["meta_l"]) }
        _ = button("コピー", "copy") { [weak self] in self?.send(["t": "copy"]) }
        _ = button("ペースト", "paste") { [weak self] in
            guard let self else { return }
            if let s = UIPasteboard.general.string, !s.isEmpty { self.send(["t": "text", "s": s]) } else { self.toast("iPad に文字がコピーされていない") }
        }
        fitButton = button("全体", "fit") { [weak self] in self?.screen.fit() }
        fitButton.isHidden = true
        let menu = button("…", "menu") {}
        menu.showsMenuAsPrimaryAction = true
        menu.menu = UIMenu(children: [
            UIAction(title: "使い方") { [weak self] _ in self?.showHelp() },
            UIAction(title: "macOS の中の補助を入れる") { [weak self] _ in self?.showMacHelp() },
            UIAction(title: "PC の QR コードを読み直す") { [weak self] _ in self?.scan() },
        ])
    }

    private func setTrackpad(_ on: Bool) {
        screen.trackpad = on
        UserDefaults.standard.set(on, forKey: "trackpad")
        modeButton.configuration?.title = on ? "🖱 パッド" : "👆 タッチ"
    }

    private func paintMods() { for (k, b) in modButtons { paint(b, (mods[k] ?? 0) > 0, lock: mods[k] == 2) } }
    private var held: [String] { ["meta_l", "alt", "ctrl", "shift"].filter { (mods[$0] ?? 0) > 0 } }
    private func spent() { for (k, v) in mods where v == 1 { mods[k] = 0 }; paintMods() }

    private func tap(_ k: String, _ extra: [String] = []) {
        send(["t": "tap", "k": k, "mods": held + extra.filter { !held.contains($0) }])
        spent()
    }

    private func typed(_ s: String) {
        if s == "\n" { tap("ret"); return }
        if !held.isEmpty, let k = Keys.forCharacter(s) { tap(k); return }
        send(["t": "text", "s": s])
        spent()
    }

    // ---- つないだキーボード
    private func press(_ p: UIPress, _ isDown: Bool) -> Bool {
        guard let k = Keys.name(p) else { return false }
        if isDown {
            if !Keys.modifiers.contains(k), !held.isEmpty { tap(k); return true }
            down.insert(k)
            send(["t": "k", "k": k, "d": true])
        } else if down.remove(k) != nil { send(["t": "k", "k": k, "d": false]) }
        return true
    }

    override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) { let r = p.filter { !press($0, true) }; if !r.isEmpty { super.pressesBegan(r, with: e) } }
    override func pressesEnded(_ p: Set<UIPress>, with e: UIPressesEvent?) { let r = p.filter { !press($0, false) }; if !r.isEmpty { super.pressesEnded(r, with: e) } }
    override func pressesCancelled(_ p: Set<UIPress>, with e: UIPressesEvent?) { let r = p.filter { !press($0, false) }; if !r.isEmpty { super.pressesCancelled(r, with: e) } }

    func letGo() {
        guard isViewLoaded else { return }
        screen.letGo()
        down = []
        heldForClick = []
        send(["t": "up"])
    }

    // ---- 画面の上の動き
    func move(_ p: CGPoint) {
        waiting = p
        let left = 0.016 - Date().timeIntervalSince(lastMove)
        if left <= 0 { flush() } else if moveTimer == nil {
            moveTimer = Timer.scheduledTimer(withTimeInterval: left, repeats: false) { [weak self] _ in self?.flush() }
        }
    }

    private func flush() {
        moveTimer?.invalidate()
        moveTimer = nil
        guard let p = waiting else { return }
        waiting = nil
        lastMove = Date()
        send(["t": "m", "x": p.x, "y": p.y])
    }

    func button(_ name: String, down: Bool, at p: CGPoint) {
        flush()
        if down {
            heldForClick = held
            for k in heldForClick { send(["t": "k", "k": k, "d": true]) }
        }
        send(["t": "b", "b": name, "d": down, "x": p.x, "y": p.y])
        if !down {
            for k in heldForClick { send(["t": "k", "k": k, "d": false]) }
            heldForClick = []
            spent()
        }
    }

    func wheel(_ n: Int, at p: CGPoint) { flush(); send(["t": "w", "n": n, "x": p.x, "y": p.y]) }

    // ---- 案内
    private func showMacHelp() {
        guard help == nil, presentedViewController == nil else { return }
        letGo()
        let h = MacHelpViewController()
        h.onOpen = { [weak self] in self?.send(["t": "terminal"]) }
        h.onInstall = { [weak self] in self?.send(["t": "macinstall"]) }
        h.modalPresentationStyle = .formSheet
        help = h
        present(h, animated: true)
        send(["t": "macline"])
    }

    private func showHelp() {
        letGo()
        let a = UIAlertController(title: "使い方", message: """
        👆 タッチ
        タップ: クリック / なぞる: スクロール
        長押しして動かす: ドラッグ / 長押しして離す: 右クリック
        2本指: 拡大と移動

        🖱 パッド
        なぞる: 矢印を動かす / タップ: クリック
        タップしてすぐなぞる: ドラッグ
        2本指: スクロール / 2本指でタップ: 右クリック

        Apple Pencil、マウス、キーボードはそのまま使える。
        ⌘ ⌥ ⌃ ⇧ は1回押すと次の1回だけ、2回押すと押しっぱなし。
        ⌘Space など iPad が使う組み合わせは、下のボタンで。
        """, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "閉じる", style: .default) { [weak self] _ in self?.becomeFirstResponder() })
        present(a, animated: true)
    }
}
