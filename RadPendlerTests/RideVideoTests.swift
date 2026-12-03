import XCTest
@testable import RadPendler

final class RideVideoTests: XCTestCase {
    private let id = "dQw4w9WgXcQ"

    func testEveryUsualLinkForm() {
        for link in ["https://youtu.be/\(id)", "youtu.be/\(id)?si=abc", "https://www.youtube.com/watch?v=\(id)",
                     "https://m.youtube.com/watch?feature=share&v=\(id)", "https://www.youtube.com/live/\(id)?si=x",
                     "https://youtube.com/shorts/\(id)", "https://www.youtube-nocookie.com/embed/\(id)", id] {
            XCTAssertEqual(RideVideo.parse(link)?.video, id, link)
        }
    }

    func testPlaylistAndStart() throws {
        let both = try XCTUnwrap(RideVideo.parse("https://www.youtube.com/watch?v=\(id)&list=PLabc_DEF-12&t=1m30s"))
        XCTAssertEqual(both.playlist, "PLabc_DEF-12")
        XCTAssertEqual(both.start, 90)
        let list = try XCTUnwrap(RideVideo.parse("https://www.youtube.com/playlist?list=PLabc_DEF-12"))
        XCTAssertNil(list.video)
        XCTAssertEqual(list.playlist, "PLabc_DEF-12")
        XCTAssertEqual(RideVideo.parse("https://youtu.be/\(id)?t=42")?.start, 42)
    }

    func testRejectsOtherThings() {
        for text in ["", "   ", "https://example.com/watch?v=\(id)", "https://www.youtube.com/", "kein link",
                     "https://youtu.be/short", "https://www.youtube.com/watch?v=\(id)\"><script>"] {
            XCTAssertNil(RideVideo.parse(text), text)
        }
    }

    func testStoredLinkReadsBackTheSame() throws {
        let source = RideVideo.Source(video: id, playlist: "PLabc_DEF-12")
        XCTAssertEqual(RideVideo.parse(source.link), source)
    }

    func testSeconds() {
        XCTAssertEqual(RideVideo.seconds("90"), 90)
        XCTAssertEqual(RideVideo.seconds("1h2m3s"), 3723)
        XCTAssertEqual(RideVideo.seconds("abc"), 0)
        XCTAssertEqual(RideVideo.seconds(nil), 0)
    }

    func testPageCarriesValuesAsJSON() {
        let page = RideVideo.page(RideVideo.Source(video: id, playlist: "PLabc"), start: 75)
        XCTAssertTrue(page.contains("\"videoId\":\"\(id)\""))
        XCTAssertTrue(page.contains("\"start\":75"))
        XCTAssertTrue(page.contains("\"list\":\"PLabc\""))
    }
}
