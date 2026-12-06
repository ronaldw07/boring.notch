//
//  FullscreenMediaDetection.swift
//  boringNotch
//
//  Created by Richard Kunkli on 06/09/2024.
//

import Foundation
import Combine
import Defaults
import MacroVisionKit

/// The quick on/off switch for hiding in full screen, from the menu bar
/// menu and its shortcut. Off is "Never hide"; on brings back the last
/// choice, so a chosen app list survives switching off and on.
enum FullScreenHiding {
    static var isOn: Bool { Defaults[.hideNotchOption] != .never }

    static func toggle() { set(!isOn) }

    static func set(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            Defaults[.hideNotchOption] = Defaults[.lastHideNotchOption]
        } else {
            Defaults[.lastHideNotchOption] = Defaults[.hideNotchOption]
            Defaults[.hideNotchOption] = .never
        }
    }
}

@MainActor
final class FullscreenMediaDetector: ObservableObject {
    static let shared = FullscreenMediaDetector()
    
    @Published var fullscreenStatus: [String: Bool] = [:]
    
    private var monitorTask: Task<Void, Never>?
    private var settingsTask: Task<Void, Never>?
    /// The last full-screen spaces seen, so a settings change applies to an
    /// app that's already full screen.
    private var spaces: [MacroVisionKit.FullScreenMonitor.SpaceInfo] = []
    
    private init() {
        startMonitoring()
    }
    
    deinit {
        monitorTask?.cancel()
        settingsTask?.cancel()
    }
    
    private func startMonitoring() {
        monitorTask = Task { @MainActor in
            let stream = await FullScreenMonitor.shared.spaceChanges()
            for await spaces in stream {
                self.spaces = spaces
                updateStatus(with: spaces)
            }
        }
        settingsTask = Task { @MainActor [weak self] in
            for await _ in Defaults.updates([.hideNotchOption, .fullScreenHiddenApps], initial: false) {
                guard let self else { return }
                self.updateStatus(with: self.spaces)
            }
        }
    }
    
    private func updateStatus(with spaces: [MacroVisionKit.FullScreenMonitor.SpaceInfo]) {
        var newStatus: [String: Bool] = [:]
        let chosenApps = Set(Defaults[.fullScreenHiddenApps])
        
        for space in spaces {
            if let uuid = space.screenUUID {
                let shouldDetect: Bool
                switch Defaults[.hideNotchOption] {
                case .nowPlayingOnly:
                    // No media app yet means nothing full screen is one.
                    if let musicSourceBundle = MusicManager.shared.bundleIdentifier {
                        shouldDetect = space.runningApps.contains(musicSourceBundle)
                    } else {
                        shouldDetect = false
                    }
                case .chosenApps:
                    shouldDetect = !chosenApps.isDisjoint(with: space.runningApps)
                case .always, .never:
                    shouldDetect = true
                }
                newStatus[uuid] = shouldDetect
            }
        }
        
        self.fullscreenStatus = newStatus
    }
}

