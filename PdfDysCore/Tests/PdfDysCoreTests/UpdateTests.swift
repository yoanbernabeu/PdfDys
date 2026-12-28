import XCTest
@testable import PdfDysCore

final class UpdateTests: XCTestCase {
    func testVersionsCompareNumberByNumber() {
        XCTAssertLessThan(AppVersion("0.3.0")!, AppVersion("0.10.0")!)
        XCTAssertEqual(AppVersion("v0.3.0"), AppVersion("0.3"))
        for bad in ["0.3.0-beta", "", "1..2", "v"] { XCTAssertNil(AppVersion(bad), bad) }
    }

    func testReleaseNeedsItsZip() throws {
        let json = """
        {"tag_name": "v0.2.0", "html_url": "https://example.com/v0.2.0", "draft": false, "prerelease": false,
         "assets": [{"name": "notes.txt", "browser_download_url": "https://example.com/notes.txt"},
                    {"name": "PdfDys-0.2.0.zip", "browser_download_url": "https://example.com/PdfDys-0.2.0.zip"}]}
        """
        let release = try XCTUnwrap(Release(json: Data(json.utf8)))
        XCTAssertEqual(release.version, AppVersion("0.2.0"))
        XCTAssertEqual(release.zip.lastPathComponent, "PdfDys-0.2.0.zip")
        // GitHub compile encore, ou version d'essai : rien à proposer.
        for (old, new) in [("PdfDys-0.2.0.zip\",", "autre.zip\","), ("\"prerelease\": false", "\"prerelease\": true")] {
            XCTAssertNil(Release(json: Data(json.replacingOccurrences(of: old, with: new).utf8)))
        }
    }

    func testOneCheckADay() {
        let now = Date.now
        XCTAssertTrue(UpdateCheck.isDue(last: nil))
        XCTAssertFalse(UpdateCheck.isDue(last: now - 3600, now: now))
        XCTAssertTrue(UpdateCheck.isDue(last: now - 25 * 3600, now: now))
        XCTAssertTrue(UpdateCheck.isDue(last: now + 3600, now: now))
    }
}
