import XCTest

/// 本物の QEMU (tests/ios-e2e.sh が動かす) につないで、操作が VM に届くかを QEMU の記録で見る
final class RemoteTests: XCTestCase {
    let trace = "/tmp/vm27-e2e/trace"
    var mark = 0

    var times = ""

    func events() -> [Substring] {
        ((try? String(contentsOfFile: trace, encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.contains("input_event_") && !$0.contains("sync") }
    }

    func since() -> String {
        Thread.sleep(forTimeInterval: 0.8)
        let all = events()
        defer { mark = all.count }
        return all.dropFirst(mark).joined(separator: "|")
    }

    func has(_ s: String, _ pattern: String, _ what: String) {
        XCTAssertNotNil(s.range(of: pattern, options: .regularExpression), "\(what): \(s.suffix(1500))")
    }

    // 届くまで最大10秒待つ。かかった時間は times に残す (遅いのか、消えたのかを分ける)
    @discardableResult
    func arrives(_ pattern: String, _ what: String) -> String {
        let start = Date()
        var s = ""
        repeat {
            Thread.sleep(forTimeInterval: 0.1)
            s = events().dropFirst(mark).joined(separator: "|")
        } while s.range(of: pattern, options: .regularExpression) == nil && Date().timeIntervalSince(start) < 10
        times += String(format: "%@: %.1f 秒\n", what, Date().timeIntervalSince(start))
        try? times.write(toFile: "/tmp/vm27-e2e/times", atomically: true, encoding: .utf8)
        has(s, pattern, what)
        let from = mark
        _ = since()
        return events().dropFirst(from).joined(separator: "|")
    }

    func testRemote() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchEnvironment["LINK"] = try String(contentsOfFile: "/tmp/vm27-e2e/link", encoding: .utf8)
        app.launch()
        let screen = app.descendants(matching: .any)["screen"].firstMatch
        XCTAssertTrue(screen.waitForExistence(timeout: 30))
        let note = app.staticTexts["note"]
        let online = note.waitForNonExistence(timeout: 20)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/vm27-e2e/start.png"))
        guard online else { return XCTFail("つながらない: \(note.label)") }
        Thread.sleep(forTimeInterval: 2)
        _ = since()
        let at = { (x: Double, y: Double) in screen.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

        at(0.5, 0.5).tap()
        arrives("axis x, value 0x[34]\\w{3}.*left, down 1.*left, down 0", "タップは左クリック")
        at(0.5, 0.5).press(forDuration: 0.8)
        arrives("right, down 1.*right, down 0", "長押しは右クリック")
        at(0.5, 0.6).press(forDuration: 0.01, thenDragTo: at(0.5, 0.4), withVelocity: .fast, thenHoldForDuration: 0)
        var s = arrives("wheel-up", "なぞるとスクロール")
        XCTAssertFalse(s.contains("left") || s.contains("right"), s)
        at(0.3, 0.4).press(forDuration: 0.7, thenDragTo: at(0.6, 0.4))
        arrives("left, down 1.*axis x.*axis x.*left, down 0", "長押しして動かすとドラッグ")
        screen.pinch(withScale: 2, velocity: 2)
        s = since()
        XCTAssertTrue(s.isEmpty, "拡大は VM に送らない: \(s)")
        app.buttons["fit"].tap()
        app.buttons["shift"].tap()
        app.buttons["key-esc"].tap()
        app.buttons["key-left"].tap()
        arrives("shift, down 1.*esc, down 1.*esc, down 0.*shift, down 0.*left, down 1", "⇧ は次の1回だけ")
        app.buttons["mode"].tap()
        at(0.4, 0.5).press(forDuration: 0.01, thenDragTo: at(0.6, 0.5))
        s = arrives("axis x", "パッドは矢印を動かす")
        XCTAssertFalse(s.contains("down 1"), s)
        app.buttons["mode"].tap()
        app.buttons["kbd"].tap()
        let type = app.textViews["type"]
        type.typeText("Hi")
        arrives("shift, down 1.*h, down 1.* i, down 1", "画面のキーボード")
        type.typeText(XCUIKeyboardKey.delete.rawValue)
        arrives("backspace, down 1", "消す")
        type.typeText("日本")
        XCTAssertTrue(app.textViews["line"].waitForExistence(timeout: 5), "補助なしの日本語は、入れ方を出す")
        s = since()
        XCTAssertFalse(s.contains("key"), s)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/vm27-e2e/help.png"))
        app.buttons["閉じる"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["kbd"].tap()
        Thread.sleep(forTimeInterval: 1)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/vm27-e2e/app.png"))
    }

    // 指紋の違う証明書にはつながない
    func testWrongPrint() throws {
        let app = XCUIApplication()
        let link = try String(contentsOfFile: "/tmp/vm27-e2e/link", encoding: .utf8)
        let f = link.range(of: "#f=")!.upperBound
        app.launchEnvironment["LINK"] = link.replacingCharacters(in: f..<link.index(f, offsetBy: 4), with: link[f...].hasPrefix("0000") ? "1111" : "0000")
        app.launch()
        XCTAssertTrue(app.staticTexts["note"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 8)
        XCTAssertTrue(app.staticTexts["note"].label.contains("つないでる"))
    }
}
