import Foundation
import Security

/// PC の QR コードの中身: http://192.168.1.5:27027/?k=鍵#f=証明書の指紋&h=名前.local
struct Link: Equatable {
    let text: String
    let hosts: [String]     // 順に試す
    let port: Int
    let key: String
    let print: String

    init?(_ s: String) {
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        func isHex(_ s: String, _ n: Int) -> Bool { s.count == n && s.unicodeScalars.allSatisfy(hex.contains) }
        guard let u = URLComponents(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme == "http",
              let host = u.host, let port = u.port,
              let key = u.queryItems?.first(where: { $0.name == "k" })?.value, isHex(key, 32) else { return nil }
        var extra = URLComponents()
        extra.query = u.fragment
        let more = { (n: String) in extra.queryItems?.first { $0.name == n }?.value ?? "" }
        guard isHex(more("f"), 64) else { return nil }
        text = s
        hosts = [host] + (more("h").isEmpty ? [] : [more("h")])
        self.port = port
        self.key = key
        print = more("f")
    }

    // 鍵なので、設定ではなくキーチェーンに置く
    private static let place: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "link", kSecAttrAccount: "pc"]

    func save() {
        Link.forget()
        var q = Link.place
        q[kSecValueData] = Data(text.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func forget() { SecItemDelete(place as CFDictionary) }

    static func load() -> Link? {
        var q = place
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return Link(String(decoding: d, as: UTF8.self))
    }
}
