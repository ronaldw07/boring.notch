import XCTest
@testable import boringNotch

final class PlaybackStateTests: XCTestCase {
    func testNothingPlayingIsTheIdlePlaceholder() {
        let state = PlaybackState(bundleIdentifier: "com.spotify.client")

        XCTAssertTrue(PlaybackState.isIdle(title: state.title, artist: state.artist))
    }

    func testARealSongNamedLikeThePlaceholderStillCounts() {
        XCTAssertFalse(PlaybackState.isIdle(title: PlaybackState.idleTitle, artist: "Some Band"))
        XCTAssertFalse(PlaybackState.isIdle(title: "Low Tide Hours", artist: ""))
    }

    func testSpotifyIsReadOftenOnlyWhileShownOrJustAfterAChange() {
        let now = Date()
        let longAgo = now.addingTimeInterval(-60)
        let justNow = now.addingTimeInterval(-1)

        XCTAssertEqual(SpotifyController.pollInterval(isWatched: true, lastChange: longAgo, now: now), SpotifyController.watchedInterval)
        XCTAssertEqual(SpotifyController.pollInterval(isWatched: false, lastChange: justNow, now: now), SpotifyController.watchedInterval)
        XCTAssertEqual(SpotifyController.pollInterval(isWatched: false, lastChange: longAgo, now: now), SpotifyController.unwatchedInterval)
    }
}
