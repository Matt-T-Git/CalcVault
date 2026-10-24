import AVFoundation
import XCTest
@testable import Calc

@MainActor
final class PlaybackTransportTests: XCTestCase {
    private func makePlayer() throws -> AVPlayer {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sample-video", withExtension: "mp4"))
        return AVPlayer(url: url)
    }

    func testRepeatedSkipsCoalesceIntoOneBurst() throws {
        let transport = PlaybackTransport(player: try makePlayer())

        transport.skip(.forward)
        transport.skip(.forward)
        transport.skip(.forward)

        XCTAssertEqual(transport.skipBurst, SkipBurst(direction: .forward, totalSeconds: 30))
        XCTAssertEqual(transport.position, 30)
        XCTAssertEqual(transport.skipTaps[.forward], 3)
    }

    func testSkippingBackNetsAgainstTheBurstAndStopsAtTheStart() throws {
        let transport = PlaybackTransport(player: try makePlayer())

        transport.skip(.forward)
        transport.skip(.back)
        transport.skip(.back)

        XCTAssertEqual(transport.skipBurst, SkipBurst(direction: .back, totalSeconds: -10))
        XCTAssertEqual(transport.position, 0)
    }

    func testBurstClearsShortlyAfterTheLastSkip() async throws {
        let transport = PlaybackTransport(player: try makePlayer())

        transport.skip(.forward)
        try await Task.sleep(for: .milliseconds(1_700))

        XCTAssertNil(transport.skipBurst)
    }

    func testScrubbingResumesPlaybackThatWasRunning() throws {
        let player = try makePlayer()
        player.play()
        let transport = PlaybackTransport(player: player)

        transport.beginScrub()
        XCTAssertEqual(player.rate, 0)
        XCTAssertFalse(transport.isPlaying)

        transport.scrub(to: 1)
        transport.endScrub()
        XCTAssertGreaterThan(player.rate, 0)
        XCTAssertTrue(transport.isPlaying)
    }

    func testScrubbingLeavesPausedPlaybackPaused() throws {
        let player = try makePlayer()
        let transport = PlaybackTransport(player: player)

        transport.beginScrub()
        transport.scrub(to: 1)
        transport.endScrub()

        XCTAssertEqual(player.rate, 0)
        XCTAssertFalse(transport.isPlaying)
    }

    func testRunReportsRateChangesMadeOutsideTheTransport() async throws {
        let player = try makePlayer()
        let transport = PlaybackTransport(player: player)
        let running = Task { await transport.run() }
        await Task.yield()

        player.play()
        for _ in 0..<50 where !transport.isPlaying {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(transport.isPlaying, "isPlaying follows a play() from another writer")

        player.pause()
        for _ in 0..<50 where transport.isPlaying {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(transport.isPlaying, "isPlaying follows a pause() from another writer")

        running.cancel()
        await running.value
    }
}
