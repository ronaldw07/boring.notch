//
//  drop.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on  04/08/24.
//  Modified by Ronald Wen — added the collapse/panel animation curves used by the close animation fix
//

import AppKit
import Foundation
import SwiftUI


public class BoringAnimations {
    @Published var notchStyle: Style = .notch
    
    init() {
        self.notchStyle = .notch
    }
    
    /// With "Reduce motion" on in System Settings > Accessibility > Display,
    /// the panel fades quickly into place instead of springing. Read on every
    /// use, so changing the setting applies without a restart.
    static var reducesMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Short and without overshoot: what every curve here becomes when
    /// motion is reduced.
    static let reducedMotionCurve = Animation.easeOut(duration: 0.15)

    var animation: Animation {
        if Self.reducesMotion { return Self.reducedMotionCurve }
        if #available(macOS 14.0, *), notchStyle == .notch {
            return Animation.spring(.bouncy(duration: 0.4))
        }
        return Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.7)
    }

    /// Ease-out quint. Used anywhere a tab's `extraContentHeight` animates
    /// back down toward zero — a spring's overshoot would carry it below
    /// zero and visibly yank the panel's bottom edge up past its resting
    /// position before settling back, so this decelerates into the target
    /// instead of springing toward it.
    var collapseCurve: Animation {
        if Self.reducesMotion { return Self.reducedMotionCurve }
        return .timingCurve(0.23, 1, 0.32, 1, duration: 0.35)
    }

    /// Opening and closing the panel itself. Applied *inside* `open()`/
    /// `close()` rather than left to callers to wrap — `close()` in
    /// particular is often called from an async Task (e.g. the hover-exit
    /// timer), and a state change made outside an active SwiftUI
    /// transaction doesn't reliably pick up an ambient `.animation(value:)`
    /// modifier the way a synchronous UI event does. Self-wrapping means it
    /// animates the same way no matter what called it.
    var panelAnimation: Animation {
        if Self.reducesMotion { return Self.reducedMotionCurve }
        return .spring(response: 0.42, dampingFraction: 1.0, blendDuration: 0)
    }

    // TODO: Move all animations to this file
    
}
