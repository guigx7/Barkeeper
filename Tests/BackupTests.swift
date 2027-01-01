import AppKit
import XCTest

final class BackupTests: XCTestCase {
    private var from: UserDefaults!, to: UserDefaults!

    override func setUp() {
        from = UserDefaults(suiteName: "BarkeeperTests.from")
        to = UserDefaults(suiteName: "BarkeeperTests.to")
    }

    override func tearDown() {
        from.removePersistentDomain(forName: "BarkeeperTests.from")
        to.removePersistentDomain(forName: "BarkeeperTests.to")
    }

    func testRoundTripReplacesWhatTheBackupDoesNotHave() throws {
        let book = ProfileBook(first: LayoutProfile(name: "Work"))
        from.set(try JSONEncoder().encode(book), forKey: ProfileStore.key)
        from.set(0.4, forKey: "hoverDelay")
        from.set("secret", forKey: "unrelated")
        to.set(true, forKey: "autoOrganize")
        try Backup.restore(Backup.data(from: from), to: to)
        XCTAssertEqual(to.double(forKey: "hoverDelay"), 0.4)
        XCTAssertEqual(try JSONDecoder().decode(ProfileBook.self, from: XCTUnwrap(to.data(forKey: ProfileStore.key))), book)
        XCTAssertFalse(to.bool(forKey: "autoOrganize"))
        XCTAssertNil(to.object(forKey: "unrelated"))
    }

    func testKeepsKeepAwakeAndMonitorChoices() throws {
        from.set("sky", forKey: "awakeTint")
        from.set(false, forKey: "awakeKeepsDisplayOn")
        from.set(true, forKey: "networkInBits")
        try Backup.restore(Backup.data(from: from), to: to)
        XCTAssertTrue(to.bool(forKey: "networkInBits"))
        XCTAssertEqual(to.string(forKey: "awakeTint"), "sky")
        XCTAssertEqual(to.object(forKey: "awakeKeepsDisplayOn") as? Bool, false)
    }

    func testRefusesRepeatedGroupsAndAnUnknownFocusProfile() throws {
        let group = MenuBarGroup()
        let groups = try JSONEncoder().encode([group, group])
        let book = try JSONEncoder().encode(ProfileBook(first: LayoutProfile(name: "Work")))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: book) as? [String: Any])
        json["beforeFocusID"] = UUID().uuidString
        let dangling = try JSONSerialization.data(withJSONObject: json)
        for (key, value) in [(GroupStore.key, groups), (ProfileStore.key, dangling)] {
            let file = try PropertyListSerialization.data(
                fromPropertyList: ["barkeeperBackup": 1, key: value] as [String: Any], format: .xml, options: 0)
            XCTAssertThrowsError(try Backup.restore(file, to: to))
        }
    }

    func testRefusesOtherFilesWithoutChangingAnything() throws {
        to.set(0.7, forKey: "hoverDelay")
        let other = try PropertyListSerialization.data(fromPropertyList: ["hoverDelay": 0.1], format: .xml, options: 0)
        let broken = try PropertyListSerialization.data(
            fromPropertyList: ["barkeeperBackup": 1, "hoverDelay": 0.1, ProfileStore.key: Data("{}".utf8)] as [String: Any], format: .xml, options: 0)
        let newer = try PropertyListSerialization.data(fromPropertyList: ["barkeeperBackup": 99], format: .xml, options: 0)
        for data in [Data("hello".utf8), other, broken, newer] {
            XCTAssertThrowsError(try Backup.restore(data, to: to))
            XCTAssertEqual(to.double(forKey: "hoverDelay"), 0.7)
        }
    }
}

final class ImageSignatureTests: XCTestCase {
    private func image(width: Int = 72, badge: Bool = false, noise: CGFloat = 0) -> CGImage {
        let context = CGContext(data: nil, width: width, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1 - noise, alpha: 1))
        context.fillEllipse(in: CGRect(x: 20, y: 10, width: 30, height: 30))
        if badge {
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fillEllipse(in: CGRect(x: 48, y: 32, width: 12, height: 12))
        }
        return context.makeImage()!
    }

    func testDetectsABadgeAndIgnoresNoise() throws {
        let base = try XCTUnwrap(ImageSignature(image()))
        XCTAssertFalse(try XCTUnwrap(ImageSignature(image())).differs(from: base))
        XCTAssertFalse(try XCTUnwrap(ImageSignature(image(noise: 0.04))).differs(from: base))
        XCTAssertTrue(try XCTUnwrap(ImageSignature(image(badge: true))).differs(from: base))
        XCTAssertTrue(try XCTUnwrap(ImageSignature(image(width: 110))).differs(from: base))
    }
}
