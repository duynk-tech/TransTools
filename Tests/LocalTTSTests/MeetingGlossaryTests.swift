import XCTest
@testable import TransTools

/// contracts/glossary.md, data-model.md `GlossaryEntry` (FR-023, FR-024).
final class MeetingGlossaryTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "MeetingGlossaryTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    // MARK: Legacy migration

    func testLegacyLinesMigrate() {
        let text = """
        sprint review
          backlog   =   danh sách việc tồn

        # ghi chú
        hợp đồng khung = framework agreement
        a = b = c
        Kubernetes → Kubernetes
         = thiếu thuật ngữ
        """
        let entries = MeetingGlossary.parseLegacy(text)
        XCTAssertEqual(entries.map(\.sourceTerm), ["sprint review", "backlog", "hợp đồng khung", "a", "Kubernetes"])
        XCTAssertEqual(entries[0].rendering, .keep)
        XCTAssertEqual(entries[1].rendering, .translate("danh sách việc tồn"))
        XCTAssertEqual(entries[2].rendering, .translate("framework agreement"))
        XCTAssertEqual(entries[3].rendering, .translate("b = c"), "splits at the first separator")
        XCTAssertTrue(entries.allSatisfy { $0.appliesTo == .both && $0.enabled })
    }

    func testFirstLoadMigratesAndKeepsTheLegacyKey() {
        defaults.set("Techcraft\nsprint = sprint", forKey: MeetingGlossary.legacyKey)
        let glossary = MeetingGlossary.load(from: defaults)
        XCTAssertEqual(glossary.entries.count, 2)
        XCTAssertEqual(defaults.string(forKey: MeetingGlossary.legacyKey), "Techcraft\nsprint = sprint")
        XCTAssertNotNil(defaults.data(forKey: MeetingGlossary.key))
        // Later edits to the legacy text no longer replace the list.
        defaults.set("other", forKey: MeetingGlossary.legacyKey)
        XCTAssertEqual(MeetingGlossary.load(from: defaults).entries.map(\.sourceTerm), ["Techcraft", "sprint"])
    }

    func testSaveWritesLegacyTextBack() {
        var glossary = MeetingGlossary(entries: [
            GlossaryEntry(sourceTerm: "Techcraft"),
            GlossaryEntry(sourceTerm: "hợp đồng khung", rendering: .translate("framework agreement"), appliesTo: .me),
            GlossaryEntry(sourceTerm: "off", enabled: false)
        ])
        glossary.save(to: defaults)
        XCTAssertEqual(defaults.string(forKey: MeetingGlossary.legacyKey), "Techcraft\nhợp đồng khung = framework agreement")
        XCTAssertEqual(MeetingGlossary.load(from: defaults), glossary)
        XCTAssertEqual(AITranslator.glossaryRules(glossary.legacyText()).count, 2)
        glossary.entries.removeAll()
        glossary.save(to: defaults)
        XCTAssertEqual(defaults.string(forKey: MeetingGlossary.legacyKey), "")
    }

    func testJSONMatchesContract() throws {
        let entry = GlossaryEntry(sourceTerm: "hợp đồng khung", rendering: .translate("framework agreement"), appliesTo: .me)
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(entry), encoding: .utf8))
        XCTAssertTrue(json.contains("\"translate\":\"framework agreement\""))
        XCTAssertTrue(json.contains("\"appliesTo\":\"me\""))
        let keep = try XCTUnwrap(String(data: JSONEncoder().encode(GlossaryEntry(sourceTerm: "x")), encoding: .utf8))
        XCTAssertTrue(keep.contains("\"keep\":{}"))
    }

    // MARK: Validation

    func testValidation() {
        let a = GlossaryEntry(sourceTerm: "Sprint")
        let duplicate = GlossaryEntry(sourceTerm: "  sprint ")
        let otherScope = GlossaryEntry(sourceTerm: "sprint", appliesTo: .me)
        let empty = GlossaryEntry(sourceTerm: "   ")
        let noText = GlossaryEntry(sourceTerm: "backlog", rendering: .translate(" "))
        let glossary = MeetingGlossary(entries: [a, duplicate, otherScope, empty, noText])
        XCTAssertEqual(glossary.problems(of: duplicate), [.duplicateTerm])
        XCTAssertEqual(glossary.problems(of: otherScope), [], "the same term may differ per stream")
        XCTAssertEqual(glossary.problems(of: empty), [.emptyTerm])
        XCTAssertEqual(glossary.problems(of: noText), [.emptyTranslation])
        XCTAssertFalse(glossary.isValid)
        XCTAssertFalse(glossary.active(for: .partner).contains { $0.id == noText.id }, "invalid entries are not applied")
    }

    // MARK: Recognition

    func testContextualStringsFollowScopeAndLimit() {
        var entries = [GlossaryEntry(sourceTerm: "Techcraft"), GlossaryEntry(sourceTerm: "hợp đồng khung", appliesTo: .me),
                       GlossaryEntry(sourceTerm: "sprint", appliesTo: .partner), GlossaryEntry(sourceTerm: "Off", enabled: false)]
        entries += (0..<150).map { GlossaryEntry(sourceTerm: "term\($0)") }
        let glossary = MeetingGlossary(entries: entries)
        let partner = glossary.contextualStrings(for: .partner)
        XCTAssertEqual(partner.count, 100)
        XCTAssertEqual(Array(partner.prefix(2)), ["Techcraft", "sprint"])
        XCTAssertFalse(partner.contains("hợp đồng khung"))
        XCTAssertTrue(glossary.contextualStrings(for: .me).contains("hợp đồng khung"))
        XCTAssertFalse(partner.contains("Off"))
    }

    // MARK: Display and translation

    func testSpellingIsNormalizedForDisplay() {
        let glossary = MeetingGlossary(entries: [GlossaryEntry(sourceTerm: "Techcraft"), GlossaryEntry(sourceTerm: "sprint review")])
        XCTAssertEqual(glossary.normalizingSpelling("welcome to techcraft, the Sprint-Review starts", role: .partner),
                       "welcome to Techcraft, the sprint review starts")
        XCTAssertEqual(glossary.normalizingSpelling("techcrafts is different", role: .partner), "techcrafts is different",
                       "only whole words match")
    }

    func testProtectAndRestore() throws {
        let glossary = MeetingGlossary(entries: [
            GlossaryEntry(sourceTerm: "Techcraft"),
            GlossaryEntry(sourceTerm: "backlog", rendering: .translate("danh sách việc tồn")),
            GlossaryEntry(sourceTerm: "back")
        ])
        let protected = glossary.protect("Techcraft will review the backlog", role: .partner)
        XCTAssertFalse(protected.text.lowercased().contains("techcraft"))
        XCTAssertFalse(protected.text.contains("backlog"))
        XCTAssertEqual(protected.replacements.count, 2, "backlog is not split into back")
        // A translator returns the placeholders untouched.
        let translated = protected.replacements.keys.sorted().reduce("Sẽ xem lại") { $0 + " " + $1 }
        let restored = try XCTUnwrap(MeetingGlossary.restore(translated, protected))
        XCTAssertTrue(restored.contains("Techcraft"))
        XCTAssertTrue(restored.contains("danh sách việc tồn"))
    }

    func testLostPlaceholderFallsBack() {
        let glossary = MeetingGlossary(entries: [GlossaryEntry(sourceTerm: "Techcraft")])
        let protected = glossary.protect("Techcraft ships today", role: .partner)
        XCTAssertNil(MeetingGlossary.restore("Hôm nay giao hàng", protected))
    }

    func testTextWithoutTermsIsUnchanged() {
        let glossary = MeetingGlossary(entries: [GlossaryEntry(sourceTerm: "Techcraft")])
        let protected = glossary.protect("Nothing to protect", role: .partner)
        XCTAssertTrue(protected.isEmpty)
        XCTAssertEqual(protected.text, "Nothing to protect")
    }

    func testVietnameseTermsMatchWithDiacritics() {
        let glossary = MeetingGlossary(entries: [GlossaryEntry(sourceTerm: "hợp đồng khung", rendering: .translate("framework agreement"), appliesTo: .me)])
        let protected = glossary.protect("Chúng ta ký Hợp đồng khung tuần sau", role: .me)
        XCTAssertEqual(protected.replacements.count, 1)
        XCTAssertTrue(glossary.protect("Chúng ta ký hợp đồng khung", role: .partner).isEmpty, "Tôi-only term")
    }
}
