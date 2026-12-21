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
}
