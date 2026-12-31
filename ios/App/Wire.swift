import CryptoKit
import Foundation
import ImageIO
import Network

/// PC のアプリとの通信。切れたら自分でつなぎ直す。呼び出しは全部メインスレッド
final class Wire {
    var onImage: (CGImage) -> Void = { _ in }
    var onMessage: ([String: Any]) -> Void = { _ in }
    var onOnline: (Bool) -> Void = { _ in }

    private let link: Link
    private let queue = DispatchQueue(label: "wire")
    private let paint = DispatchQueue(label: "paint", qos: .userInteractive)
    private var conn: NWConnection?
    private var turn = 0
    private var heard = Date()
    private var watch: Timer?
    private var retry: DispatchWorkItem?
    private(set) var online = false
    private var canvas: CGContext?      // paint だけが触る

    init(_ link: Link) { self.link = link }

    func start() {
        guard watch == nil else { return }
        connect()
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.conn != nil else { return }
            if Date().timeIntervalSince(self.heard) > (self.online ? 12 : 6) { self.lost() }
        }
    }

    func stop() {
        watch?.invalidate()
        watch = nil
        retry?.cancel()
        let c = conn
        conn = nil
        c?.cancel()
        set(false)
    }

    private func set(_ on: Bool) {
        if online != on {
            online = on
            onOnline(on)
        }
    }

    private func lost() {
        let c = conn
        conn = nil
        c?.cancel()
        set(false)
        guard watch != nil else { return }
        turn += 1
        let again = DispatchWorkItem { [weak self] in self?.connect() }
        retry = again
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: again)
    }

    private func connect() {
        guard watch != nil || turn == 0 else { return }
        guard let url = URL(string: "wss://\(link.hosts[turn % link.hosts.count]):\(link.port)/ws?k=\(link.key)") else { return }
        let tls = NWProtocolTLS.Options()
        let want = link.print
        // QR コードで受け取った指紋と同じ証明書だけを信じる
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, done in
            let t = sec_trust_copy_ref(trust).takeRetainedValue()
            let first = (SecTrustCopyCertificateChain(t) as? [SecCertificate])?.first
            let sum = first.map { SHA256.hash(data: SecCertificateCopyData($0) as Data).map { String(format: "%02x", $0) }.joined() }
            done(sum == want)
        }, queue)
        let p = NWParameters(tls: tls)
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        p.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        let c = NWConnection(to: .url(url), using: p)
        conn = c
        heard = Date()
        c.stateUpdateHandler = { [weak self, weak c] state in
            DispatchQueue.main.async {
                guard let self, let c, self.conn === c else { return }
                switch state {
                case .ready:
                    self.heard = Date()
                    self.set(true)
                    self.receive(c)
                case .failed, .cancelled: self.lost()
                default: break      // waiting は、見張りの時間切れで次のアドレスへ
                }
            }
        }
        c.start(queue: queue)
    }

    private func receive(_ c: NWConnection) {
        c.receiveMessage { [weak self, weak c] data, context, _, error in
            guard let self, let c else { return }
            let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            let ended = error != nil || meta == nil || meta?.opcode == .close
            DispatchQueue.main.async {
                guard self.conn === c else { return }
                self.heard = Date()
                if ended { self.lost(); return }
                if let data, meta?.opcode == .text, let m = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { self.onMessage(m) }
            }
            if ended { return }
            if let data, meta?.opcode == .binary { self.paint.async { self.draw(data, c) } }
            self.receive(c)
        }
    }

    // 1, 番号(4), 幅, 高さ, 数 (2ずつ), それぞれ x y w h (2ずつ) 長さ(4) JPEG
    private func draw(_ d: Data, _ c: NWConnection) {
        let b = [UInt8](d)
        func n16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func n32(_ i: Int) -> Int { n16(i) | n16(i + 2) << 16 }
        guard b.count >= 11, b[0] == 1 else { return }
        let seq = n32(1), w = n16(5), h = n16(7)
        if canvas?.width != w || canvas?.height != h {
            canvas = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            canvas?.interpolationQuality = .none
        }
        var at = 11
        for _ in 0..<n16(9) {
            guard at + 12 <= b.count else { break }
            let x = n16(at), y = n16(at + 2), rw = n16(at + 4), rh = n16(at + 6), len = n32(at + 8)
            at += 12
            guard at + len <= b.count else { break }
            if let s = CGImageSourceCreateWithData(Data(b[at..<at + len]) as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) {
                canvas?.draw(i, in: CGRect(x: x, y: h - y - rh, width: rw, height: rh))
            }
            at += len
        }
        let image = canvas?.makeImage()
        DispatchQueue.main.async {
            guard self.conn === c else { return }
            if let image { self.onImage(image) }
            self.send(["t": "ack", "seq": seq])
        }
    }

    func send(_ m: [String: Any]) {
        guard online, let conn, let d = try? JSONSerialization.data(withJSONObject: m) else { return }
        let context = NWConnection.ContentContext(identifier: "m", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        conn.send(content: d, contentContext: context, isComplete: true, completion: .idempotent)
    }
}
