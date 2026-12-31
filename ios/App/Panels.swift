import AVFoundation
import UIKit

/// PC の QR コードを読み取る
final class ScanViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onLink: (Link) -> Void = { _ in }
    var canCancel = false
    private let session = AVCaptureSession(), label = UILabel(), work = DispatchQueue(label: "camera")
    private var preview: AVCaptureVideoPreviewLayer?, rotation: AVCaptureDevice.RotationCoordinator?, watching: NSKeyValueObservation?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "PC とつなぐ"
        view.backgroundColor = .black
        if canCancel { navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }) }
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "リンクを貼る", primaryAction: UIAction { [weak self] _ in self?.paste() })
        label.numberOfLines = 0
        label.textAlignment = .center
        label.textColor = .white
        label.backgroundColor = UIColor(white: 0, alpha: 0.6)
        label.text = "PC で iPad-Remote.cmd を開いて、出てきた QR コードを映して。\niPad と PC は同じ Wi-Fi につないで。"
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: view.leadingAnchor), label.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                     label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20), label.heightAnchor.constraint(greaterThanOrEqualToConstant: 70)])
        AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { ok ? self.open() : self.say("カメラが使えない。設定アプリの VM27 Remote でカメラをオンにするか、右上からリンクを貼って。") } }
    }

    private func say(_ s: String) { label.text = s }

    private func open() {
        guard let cam = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else {
            say("カメラが見つからない。右上からリンクを貼って。")
            return
        }
        session.addInput(input)
        let out = AVCaptureMetadataOutput()
        guard session.canAddOutput(out) else { return }
        session.addOutput(out)
        out.setMetadataObjectsDelegate(self, queue: .main)
        out.metadataObjectTypes = [.qr]
        let p = AVCaptureVideoPreviewLayer(session: session)
        p.videoGravity = .resizeAspectFill
        view.layer.insertSublayer(p, at: 0)
        preview = p
        let r = AVCaptureDevice.RotationCoordinator(device: cam, previewLayer: p)
        rotation = r
        watching = r.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { r, _ in
            let a = r.videoRotationAngleForHorizonLevelPreview
            if let c = p.connection, c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
        }
        view.setNeedsLayout()
        work.async { self.session.startRunning() }
    }

    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); preview?.frame = view.bounds }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); work.async { self.session.stopRunning() } }

    func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from c: AVCaptureConnection) {
        for case let q as AVMetadataMachineReadableCodeObject in objects { if let s = q.stringValue { take(s) } }
    }

    private func take(_ s: String) {
        guard !done else { return }
        guard let l = Link(s) else { say("これは違う QR コードみたい。PC のアプリが古いときは、新しい zip の iPad-Remote.cmd を使って。"); return }
        done = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onLink(l)
    }

    private func paste() {
        let a = UIAlertController(title: "リンクを貼る", message: "PC のページで QR コードの下に出ている http:// の行", preferredStyle: .alert)
        a.addTextField { $0.keyboardType = .URL; $0.accessibilityIdentifier = "link" }
        a.addAction(UIAlertAction(title: "やめる", style: .cancel))
        a.addAction(UIAlertAction(title: "つなぐ", style: .default) { [weak self] _ in self?.take(a.textFields?.first?.text ?? "") })
        present(a, animated: true)
    }
}

/// macOS の中の補助 (日本語の入力とコピペ用) を入れる案内
final class MacHelpViewController: UIViewController {
    var onOpen: () -> Void = {}, onInstall: () -> Void = {}
    var line = "" { didSet { lineView.text = line } }
    private let lineView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "macHelp"
        func label(_ s: String, _ style: UIFont.TextStyle = .body) -> UILabel {
            let l = UILabel()
            l.text = s
            l.numberOfLines = 0
            l.font = .preferredFont(forTextStyle: style)
            return l
        }
        func button(_ s: String, _ f: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.filled()
            c.title = s
            return UIButton(configuration: c, primaryAction: UIAction { _ in f() })
        }
        lineView.isEditable = false
        lineView.isScrollEnabled = false
        lineView.text = line
        lineView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        lineView.accessibilityIdentifier = "line"
        let s = UIStackView(arrangedSubviews: [
            label("macOS の中の補助を入れる", .title2),
            label("日本語をそのまま入れるのとコピペに必要。英数字だけなら要らない。macOS の初期設定が終わって、デスクトップが出てからやって。"),
            label("1. ターミナルを開く。この画面を横によけるか閉じて、ウインドウが出たのを確かめる。"), button("ターミナルを開く") { [weak self] in self?.onOpen() },
            label("2. ターミナルが前に出ている状態で押すと、下の1行を自動で打つ。"), button("補助を入れる") { [weak self] in self?.onInstall() },
            label("記号が違う文字で出たら、macOS のキーボードを U.S. か ABC にしてやり直すか、下の行を手で打って。", .footnote), lineView,
            button("閉じる") { [weak self] in self?.dismiss(animated: true) },
        ])
        s.axis = .vertical
        s.spacing = 12
        let scroll = UIScrollView()
        for v in [scroll, s] { v.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(scroll)
        scroll.addSubview(s)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            s.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24), s.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            s.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 24), s.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -24),
        ])
    }
}
