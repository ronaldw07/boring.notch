//
//  UpdateNotice.swift
//  boringNotch
//
//  After Chora updates itself and relaunches, the closed notch says so for a
//  few seconds. Also checks for updates every few minutes, so a release
//  reaches people sooner than Sparkle's one-hour minimum.
//

import Defaults
import Foundation
import Sparkle

enum UpdateNoticeRule {
    /// Another build than the one last seen. Not just a higher one: a test
    /// build's made-up number would otherwise hide every real update after
    /// it. With no record yet, only when an earlier build ran here (it left
    /// Sparkle's check time behind); a fresh install says nothing.
    static func shouldAnnounce(current: Int, lastSeen: Int?, ranBefore: Bool) -> Bool {
        guard let lastSeen else { return ranBefore }
        return current != lastSeen
    }
}

@MainActor
enum UpdateNotice {
    private static let checkEvery: TimeInterval = 10 * 60
    /// Lets the launch animation finish before the notice comes in.
    private static let showAfter: Duration = .seconds(3)
    private static var timer: Timer?

    static func announceIfUpdated() {
        let info = Bundle.main.infoDictionary
        guard let current = Int(info?["CFBundleVersion"] as? String ?? "") else { return }
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let ranBefore = UserDefaults.standard.object(forKey: "SULastCheckTime") != nil
        let announce = UpdateNoticeRule.shouldAnnounce(
            current: current, lastSeen: Defaults[.lastSeenBuild], ranBefore: ranBefore)
        Defaults[.lastSeenBuild] = current
        guard announce else { return }
        Task {
            try? await Task.sleep(for: showAfter)
            EventHeadsUp.shared.show(EventHeadsUpNotice(
                title: "Chora updated", detail: "v\(version)", icon: "sparkles", color: .systemYellow))
        }
    }

    static func checkOften(_ updater: SPUUpdater) {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: checkEvery, repeats: true) { _ in
            Task { @MainActor in
                guard updater.automaticallyChecksForUpdates, !updater.sessionInProgress else { return }
                updater.checkForUpdatesInBackground()
            }
        }
    }
}
