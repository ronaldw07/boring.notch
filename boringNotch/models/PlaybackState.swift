//
//  PlaybackState.swift
//  boringNotch
//
//  Created by Alexander on 2025-03-29.
//

import Foundation

enum RepeatMode: Int, Codable {
    case off = 1
    case one = 2
    case all = 3
}

struct PlaybackState {
    /// Shown in place of a song while no music app has one loaded.
    static let idleTitle = "Not playing"

    /// The placeholder rather than a real track, so there's nothing to look up.
    static func isIdle(title: String, artist: String) -> Bool {
        title == idleTitle && artist.isEmpty
    }

    var bundleIdentifier: String
    var isPlaying: Bool = false
    var title: String = PlaybackState.idleTitle
    var artist: String = ""
    var album: String = ""
    var currentTime: Double = 0
    /// Whether `currentTime` came from the source app/device itself, versus
    /// being carried forward or guessed by a controller between real reports.
    /// `MusicManager` uses this to know when it's safe to trust a position
    /// update over its own extrapolation of the last authoritative one.
    var isCurrentTimeAuthoritative: Bool = true
    /// Whether `currentTime` was read from the player at this instant, rather
    /// than pushed by it whenever it felt like reporting. A live position is
    /// simply the truth and needs none of the corroboration and staleness
    /// checks that exist to second-guess the streamed ones.
    var isPositionLive: Bool = false
    var duration: Double = 0
    var playbackRate: Double = 1
    var isShuffled: Bool = false
    var repeatMode: RepeatMode = .off
    var lastUpdated: Date = Date.distantPast
    var artwork: Data?
    var volume: Double = 0.5
    var isFavorite: Bool = false
}

extension PlaybackState: Equatable {
    static func == (lhs: PlaybackState, rhs: PlaybackState) -> Bool {
        return lhs.bundleIdentifier == rhs.bundleIdentifier
            && lhs.isPlaying == rhs.isPlaying
            && lhs.title == rhs.title
            && lhs.artist == rhs.artist
            && lhs.album == rhs.album
            && lhs.currentTime == rhs.currentTime
            && lhs.duration == rhs.duration
            && lhs.isShuffled == rhs.isShuffled
            && lhs.repeatMode == rhs.repeatMode
            && lhs.artwork == rhs.artwork
            && lhs.isFavorite == rhs.isFavorite
    }
}
