import XCTest
@testable import CakraCore

final class ReleaseNotesTests: XCTestCase {
    func testParsesVersionSectionsOnly() {
        let md = """
        # Changelog

        Intro text.

        ## Versioning

        - not a release note

        ## 1.1.0 — Unreleased

        New standards and tools.

        ### Map making

        - **New:** Cut areas.
        - **Improved:** Colours follow
          IOF Rev. 4.

        ### App

        - **Fixed:** sheets close.

        ## 1.0.0 — 2026-01-01

        First release.

        - Plain entry.
        """
        let notes = ReleaseNotes(markdown: md)
        XCTAssertEqual(notes.versions.map(\.number), ["1.1.0", "1.0.0"])
        let v = notes.version("1.1.0")!
        XCTAssertEqual(v.status, "Unreleased")
        XCTAssertEqual(v.summary, "New standards and tools.")
        XCTAssertEqual(v.groups.map(\.title), ["Map making", "App"])
        XCTAssertEqual(v.groups[0].entries, [.init(kind: "New", text: "Cut areas."), .init(kind: "Improved", text: "Colours follow IOF Rev. 4.")])
        XCTAssertEqual(v.counts.map(\.kind), ["New", "Improved", "Fixed"])
        XCTAssertEqual(v.groups[1].entries.first?.text, "Sheets close.", "First letter capitalized")
        XCTAssertEqual(v.entryCount, 3)
        XCTAssertEqual(notes.versions[1].groups.first?.entries, [.init(kind: "", text: "Plain entry.")])
    }

    func testRepositoryChangelog() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../CHANGELOG.md")
        let notes = ReleaseNotes(markdown: try String(contentsOf: url, encoding: .utf8))
        XCTAssertFalse(notes.versions.isEmpty)
        for v in notes.versions {
            XCTAssertGreaterThan(v.entryCount, 0, v.number)
            XCTAssertFalse(v.summary.isEmpty, v.number)
            for g in v.groups { for e in g.entries { XCTAssertTrue(["New", "Improved", "Fixed"].contains(e.kind), e.text) } }
        }
    }
}
