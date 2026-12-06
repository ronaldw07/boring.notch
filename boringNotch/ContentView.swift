//
//  ContentView.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan Goswami  on 02/08/24
//  Modified by Richard Kunkli on 24/08/2024.
//  Modified by Ronald Wen — fixed the notch's open/close animation (teleport + flicker) and added CursorLock for click-through cursor control
//

import AVFoundation
import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI
import SwiftUIIntrospect

@MainActor
struct ContentView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var webcamManager = WebcamManager.shared

    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var timerManager = TimerManager.shared
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject var brightnessManager = BrightnessManager.shared
    @ObservedObject var volumeManager = VolumeManager.shared
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false
    @State private var notchWidth: CGFloat = 0
    @State private var cursorOnRight = false
    @State private var openedByTimerFinish = false
    @State private var anyDropDebounceTask: Task<Void, Never>?

    @State private var gestureProgress: CGFloat = .zero

    @State private var haptics: Bool = false

    /// 1–5 switch tabs while the pointer is over the open notch.
    @State private var tabKeyMonitor: Any?
    @State private var tabKeysHaveFocus = false

    @Namespace var albumArtNamespace

    @Default(.useMusicVisualizer) var useMusicVisualizer

    @Default(.showNotHumanFace) var showNotHumanFace

    // Shared interactive spring for movement/resizing to avoid conflicting animations
    private let animationSpring = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)

    /// Nudges the running timer's readout toward the screen edge instead of
    /// sitting dead-centre in its slot. Offset rather than padding or a
    /// different alignment so it stays a pure visual shift — the live
    /// activity's overall width is unchanged, and so is where it sits
    /// relative to the physical notch.
    private let timerReadoutEdgeNudge: CGFloat = 8

    private let extendedHoverPadding: CGFloat = 30
    private let zeroHeightHoverPadding: CGFloat = 10

    private var topCornerRadius: CGFloat {
       ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.top
                : cornerRadiusInsets.closed.top
    }

    private var currentNotchShape: NotchShape {
        NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.bottom
                : cornerRadiusInsets.closed.bottom
        )
    }

    private var computedChinWidth: CGFloat {
        var chinWidth: CGFloat = vm.closedNotchSize.width

        if coordinator.expandingView.type == .battery && coordinator.expandingView.show
            && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
        {
            chinWidth = 640
        } else if (!coordinator.expandingView.show || coordinator.expandingView.type == .music)
            && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        } else if !coordinator.expandingView.show && vm.notchState == .closed
            && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace]
            && !vm.hideOnClosed
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        }

        return chinWidth
    }

    var body: some View {
        // Calculate scale based on gesture progress only
        let gestureScale: CGFloat = {
            guard gestureProgress != 0 else { return 1.0 }
            let scaleFactor = 1.0 + gestureProgress * 0.01
            return max(0.6, scaleFactor)
        }()
        
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout()
                    .frame(alignment: .top)
                    .padding(
                        .horizontal,
                        vm.notchState == .open
                        ? Defaults[.cornerRadiusScaling]
                        ? (cornerRadiusInsets.opened.top) : (cornerRadiusInsets.opened.bottom)
                        : cornerRadiusInsets.closed.bottom
                    )
                    .padding([.horizontal, .bottom], vm.notchState == .open ? 12 : 0)
                    .background(.black)
                    .clipShape(currentNotchShape)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(.black)
                            .frame(height: 1)
                            .padding(.horizontal, topCornerRadius)
                    }
                    .shadow(
                        color: ((vm.notchState == .open || isHovering) && Defaults[.enableShadow])
                            ? .black.opacity(0.7) : .clear, radius: Defaults[.cornerRadiusScaling] ? 6 : 4
                    )
                    .padding(
                        .bottom,
                        vm.effectiveClosedNotchHeight == 0 ? 10 : 0
                    )
                
                mainLayout
                    // Top-aligned: a plain .frame centers a child that reports
                    // taller than the proposal, so any overflow would split
                    // evenly and push the header off the top of the screen.
                    // Growth from a tab's extra content is added here so it
                    // extends downward instead.
                    //
                    // minHeight rather than height, and a real number rather
                    // than nil when closed: nil hands the height back to the
                    // child's intrinsic size, and SwiftUI can't interpolate
                    // nil -> a number, so opening snapped the frame for one
                    // frame instead of animating it. As a minimum it's one
                    // animatable number in both directions, while closed
                    // content that genuinely needs more room (a sneak peek)
                    // can still grow past it.
                    .frame(
                        minHeight: vm.notchState == .open
                            ? vm.notchSize.height + vm.extraContentHeight
                            : vm.effectiveClosedNotchHeight,
                        alignment: .top
                    )
                    .conditionalModifier(true) { view in
                        // The panel's own open/close animation now lives
                        // inside BoringViewModel.open()/close() themselves
                        // (animationLibrary.panelAnimation) rather than here.
                        // close() in particular is often called from an
                        // async Task (the hover-exit timer, the sharing-
                        // finished handler), and a state change made outside
                        // an active SwiftUI transaction doesn't reliably
                        // pick up a `.animation(value:)` modifier the way a
                        // synchronous change does — which is what made
                        // closing snap instead of animate while opening
                        // (always triggered from a direct, synchronous
                        // withAnimation call) stayed smooth.
                        view
                            .animation(.smooth, value: gestureProgress)
                    }
                    .contentShape(Rectangle())
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { notchWidth = geo.size.width }
                                .onChange(of: geo.size.width) { _, width in notchWidth = width }
                        }
                    )
                    .onHover { hovering in
                        handleHover(hovering)
                    }
                    .onContinuousHover { phase in
                        guard case .active(let location) = phase, notchWidth > 0 else { return }
                        let onRight = location.x > notchWidth / 2
                        if onRight != cursorOnRight { cursorOnRight = onRight }
                    }
                    .onTapGesture {
                        guard !isOffForFullScreen else { return }
                        doOpenFromPointer()
                    }
                    .conditionalModifier(Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .down) { translation, phase in
                                handleDownGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(Defaults[.closeGestureEnabled] && Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .up, ignoresMouseWheel: true) { translation, phase in
                                handleUpGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(Defaults[.enableGestures]) { view in
                        view
                            // Scroll only: a drag recognizer here would sit above
                            // the mirror's own zoom drag and compete with it.
                            .panGesture(direction: .left, usesDragGesture: false) { _, phase in
                                handleSideGesture(step: 1, phase: phase)
                            }
                            .panGesture(direction: .right, usesDragGesture: false) { _, phase in
                                handleSideGesture(step: -1, phase: phase)
                            }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .sharingDidFinish)) { _ in
                        if vm.notchState == .open && !isHovering && !vm.isBatteryPopoverActive {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if self.vm.notchState == .open && !self.isHovering && !self.vm.isBatteryPopoverActive && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .onChange(of: vm.notchState) { _, newState in
                        if newState == .closed && isHovering {
                            withAnimation {
                                isHovering = false
                            }
                        }
                    }
                    .onChange(of: vm.isBatteryPopoverActive) {
                        if !vm.isBatteryPopoverActive && !isHovering && vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if !self.vm.isBatteryPopoverActive && !self.isHovering && self.vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .sensoryFeedback(.alignment, trigger: haptics)
                    .onChange(of: isHovering) { updateTabKeys() }
                    .onChange(of: vm.notchState) { updateTabKeys() }
                    .onChange(of: coordinator.currentView) { old, new in
                        updateTabKeys()
                        // The calendar and clipboard shrink themselves when they
                        // disappear, which is only once the switch has finished
                        // animating; start shrinking now, alongside the switch.
                        if [.calendar, .clipboard].contains(old), new != old {
                            vm.setExtraContentHeight(0)
                        }
                    }
                    // A card or tab that gave the keyboard back while the
                    // pointer is still here: take it again.
                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                        if note.object is BoringNotchSkyLightWindow { updateTabKeys() }
                    }
                    .contextMenu {
                        Button("Settings") {
                            DispatchQueue.main.async {
                                SettingsWindowController.shared.showWindow()
                            }
                        }
                        .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
                        //                    Button("Edit") { // Doesnt work....
                        //                        let dn = DynamicNotch(content: EditPanelView())
                        //                        dn.toggle()
                        //                    }
                        //                    .keyboardShortcut("E", modifiers: .command)
                    }
                if vm.chinHeight > 0 {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: computedChinWidth, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, 8)
        // Two frames, not one, because the panel has to answer two different
        // questions with two different numbers.
        //
        // The tab content is vertically greedy (ClipboardView et al are
        // maxHeight: .infinity), so the panel is exactly as tall as whatever
        // height gets proposed to it. Propose the window's own height and the
        // panel silently tracks the *window* instead of extraContentHeight —
        // which is what made collapsing teleport: expanding grows the window
        // up front so the panel had something new to fill, but collapsing
        // deliberately holds the window tall until the animation finishes, so
        // nothing moved until the window snapped shut at the end.
        //
        // So: an inner box sized off extraContentHeight — the animated value,
        // and the only thing the panel should ever measure against — and an
        // outer frame that fills the window and top-aligns that box, so the
        // panel stays glued to the screen's top edge instead of drifting to
        // the middle whenever the box is shorter than the window. At rest the
        // box and the window are the same height, so this changes nothing
        // about how the notch sits; it only differs mid-collapse, which is
        // exactly the window of time that was broken.
        .frame(height: windowSize.height + vm.extraContentHeight, alignment: .top)
        .frame(maxWidth: windowSize.width, maxHeight: .infinity, alignment: .top)
        // Sits above everything so the arrow wins wherever AppKit would
        // otherwise substitute a cursor of its own.
        .overlay(CursorLock())
        .compositingGroup()
        .scaleEffect(
            x: gestureScale,
            y: gestureScale,
            anchor: .top
        )
        .animation(.smooth, value: gestureProgress)
        .background(dragDetector)
        .preferredColorScheme(.dark)
        .environmentObject(vm)
        .onChange(of: vm.anyDropZoneTargeting) { _, isTargeted in
            anyDropDebounceTask?.cancel()

            if isTargeted {
                if vm.notchState == .closed {
                    coordinator.currentView = .shelf
                    doOpen()
                }
                return
            }

            anyDropDebounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }

                if vm.dropEvent {
                    vm.dropEvent = false
                    return
                }

                vm.dropEvent = false
                if !SharingStateManager.shared.preventNotchClose {
                    vm.close()
                }
            }
        }
        .onChange(of: timerManager.justFinished) { _, finished in
            guard finished != nil else { return }
            // Unlike the drop-zone auto-open above, this one doesn't
            // schedule a close afterward — a finished timer should sit
            // there until acknowledged, not vanish on its own.
            coordinator.currentView = .timer
            if vm.notchState == .closed {
                openedByTimerFinish = true
                doOpen()
            }
            // Already looking at this screen when it finished. Deferred so
            // every other screen has marked itself first.
            if isHovering {
                DispatchQueue.main.async { acknowledgeTimerFinish() }
            }
        }
        .onChange(of: vm.notchState) { _, state in
            if state == .closed { openedByTimerFinish = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .timerFinishAcknowledged)) { note in
            guard openedByTimerFinish, !isHovering, vm.notchState == .open,
                  (note.object as? String) != vm.screenUUID else { return }
            openedByTimerFinish = false
            vm.close()
        }
    }

    /// Every screen's notch opens when a timer finishes. Once it's been seen
    /// on one of them, the rest have done their job and close.
    private func acknowledgeTimerFinish() {
        guard timerManager.justFinished != nil else { return }
        openedByTimerFinish = false
        NotificationCenter.default.post(name: .timerFinishAcknowledged, object: vm.screenUUID)
    }

    @ViewBuilder
    func NotchLayout() -> some View {
        VStack(alignment: .leading) {
            VStack(alignment: .leading) {
                if coordinator.helloAnimationRunning {
                    Spacer()
                    HelloAnimation(onFinish: {
                        vm.closeHello()
                    }).frame(
                        width: getClosedNotchSize().width,
                        height: 80
                    )
                    .padding(.top, 40)
                    Spacer()
                } else {
                    if coordinator.expandingView.type == .battery && coordinator.expandingView.show
                        && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
                    {
                        HStack(spacing: 0) {
                            HStack {
                                Text(batteryModel.statusText)
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                            }

                            Rectangle()
                                .fill(.black)
                                .frame(width: vm.closedNotchSize.width + 10)

                            HStack {
                                BoringBatteryView(
                                    batteryWidth: 30,
                                    isCharging: batteryModel.isCharging,
                                    isInLowPowerMode: batteryModel.isInLowPowerMode,
                                    isPluggedIn: batteryModel.isPluggedIn,
                                    levelBattery: batteryModel.levelBattery,
                                    isForNotification: true
                                )
                            }
                            .frame(width: 76, alignment: .trailing)
                        }
                        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
                      } else if let notice = coordinator.eventHeadsUp, vm.notchState == .closed, !vm.hideOnClosed {
                          EventHeadsUpView(notice: notice, notchWidth: vm.closedNotchSize.width)
                              .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
                              .transition(.opacity)
                      } else if coordinator.sneakPeek.show && Defaults[.inlineHUD] && (coordinator.sneakPeek.type != .music) && (coordinator.sneakPeek.type != .battery) && vm.notchState == .closed {
                          InlineHUD(type: $coordinator.sneakPeek.type, value: $coordinator.sneakPeek.value, icon: $coordinator.sneakPeek.icon, hoverAnimation: $isHovering, gestureProgress: $gestureProgress)
                              .transition(.opacity)
                      } else if showsMusicAndTimer {
                          MusicAndTimerLiveActivity()
                              .frame(alignment: .center)
                      } else if timerManager.isAnythingRunning && vm.notchState == .closed && !vm.hideOnClosed {
                          // A deliberately started timer is a more
                          // intentional signal than ambient background
                          // music, so it wins the closed-notch slot first.
                          TimerLiveActivity()
                              .frame(alignment: .center)
                      } else if (!coordinator.expandingView.show || coordinator.expandingView.type == .music) && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle) && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed {
                          MusicLiveActivity()
                              .frame(alignment: .center)
                      } else if !coordinator.expandingView.show && vm.notchState == .closed && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace] && !vm.hideOnClosed  {
                          BoringFaceAnimation()
                       } else if vm.notchState == .open {
                           BoringHeader()
                               .frame(height: max(24, vm.effectiveClosedNotchHeight))
                               .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
                       } else {
                           Rectangle().fill(.clear).frame(width: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
                       }

                      if coordinator.sneakPeek.show {
                          if (coordinator.sneakPeek.type != .music) && (coordinator.sneakPeek.type != .battery) && !Defaults[.inlineHUD] && vm.notchState == .closed {
                              SystemEventIndicatorModifier(
                                  eventType: $coordinator.sneakPeek.type,
                                  value: $coordinator.sneakPeek.value,
                                  icon: $coordinator.sneakPeek.icon,
                                  sendEventBack: { newVal in
                                      switch coordinator.sneakPeek.type {
                                      case .volume:
                                          VolumeManager.shared.setAbsolute(Float32(newVal))
                                      case .brightness:
                                          BrightnessManager.shared.setAbsolute(value: Float32(newVal))
                                      default:
                                          break
                                      }
                                  }
                              )
                              .padding(.bottom, 10)
                              .padding(.leading, 4)
                              .padding(.trailing, 8)
                          }
                          // Old sneak peek music
                          else if coordinator.sneakPeek.type == .music {
                              if vm.notchState == .closed && !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard {
                                  HStack(alignment: .center) {
                                      Image(systemName: "music.note")
                                      GeometryReader { geo in
                                          MarqueeText(.constant(musicManager.songTitle + " - " + musicManager.artistName),  textColor: Defaults[.playerColorTinting] ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6) : .gray, minDuration: 1, frameWidth: geo.size.width)
                                      }
                                  }
                                  .foregroundStyle(.gray)
                                  .padding(.bottom, 10)
                              }
                          }
                      }
                  }
              }
              .conditionalModifier((coordinator.sneakPeek.show && (coordinator.sneakPeek.type == .music) && vm.notchState == .closed && !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard) || (coordinator.sneakPeek.show && (coordinator.sneakPeek.type != .music) && (vm.notchState == .closed))) { view in
                  view
                      .fixedSize()
              }
              .zIndex(2)
            if vm.notchState == .open {
                VStack {
                    switch coordinator.currentView {
                    case .home:
                        // Coming from an expanded tab, the panel is still tall
                        // while it shrinks; the album art sizes to the height it
                        // gets, so without this it starts huge and shrinks.
                        // The enlarged mirror is the one Home view that uses
                        // the extra height.
                        NotchHomeView(albumArtNamespace: albumArtNamespace)
                            .padding(.bottom, vm.isMirrorEnlarged ? 0 : vm.extraContentHeight)
                    case .shelf:
                        ShelfView()
                    case .clipboard:
                        // No explicit height: it fills whatever the notch's own
                        // frame leaves after the header, same as Home and Shelf.
                        // Asking for the full notch height *plus* the header's
                        // is what made this overflow.
                        ClipboardView()
                    case .timer:
                        TimerTabView()
                    case .calendar:
                        CalendarTabView()
                    }
                }
                .transition(
                    .scale(scale: 0.8, anchor: .top)
                    .combined(with: .opacity)
                    .animation(.smooth(duration: 0.35))
                )
                .zIndex(1)
                .allowsHitTesting(vm.notchState == .open)
                .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
            }
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $vm.generalDropTargeting))
    }

    @ViewBuilder
    func BoringFaceAnimation() -> some View {
        HStack {
            HStack {
                Rectangle()
                    .fill(.clear)
                    .frame(
                        width: max(0, vm.effectiveClosedNotchHeight - 12),
                        height: max(0, vm.effectiveClosedNotchHeight - 12)
                    )
                Rectangle()
                    .fill(.black)
                    .frame(width: vm.closedNotchSize.width - 20)
                MinimalFaceFeatures()
            }
        }.frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    func MusicLiveActivity() -> some View {
        HStack {
            Image(nsImage: musicManager.albumArt)
                .resizable()
                .clipped()
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed)
                )
                .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace)
                .frame(
                    width: max(0, vm.effectiveClosedNotchHeight - 12),
                    height: max(0, vm.effectiveClosedNotchHeight - 12)
                )

            Rectangle()
                .fill(.black)
                .overlay(
                    HStack(alignment: .top) {
                        if coordinator.expandingView.show
                            && coordinator.expandingView.type == .music
                        {
                            MarqueeText(
                                .constant(musicManager.songTitle),
                                textColor: Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor) : Color.gray,
                                minDuration: 0.4,
                                frameWidth: 100
                            )
                            .opacity(
                                (coordinator.expandingView.show
                                    && Defaults[.sneakPeekStyles] == .inline)
                                    ? 1 : 0
                            )
                            Spacer(minLength: vm.closedNotchSize.width)
                            // Song Artist
                            Text(musicManager.artistName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(
                                    Defaults[.coloredSpectrogram]
                                        ? Color(nsColor: musicManager.avgColor)
                                        : Color.gray
                                )
                                .opacity(
                                    (coordinator.expandingView.show
                                        && coordinator.expandingView.type == .music
                                        && Defaults[.sneakPeekStyles] == .inline)
                                        ? 1 : 0
                                )
                        }
                    }
                )
                .frame(
                    width: (coordinator.expandingView.show
                        && coordinator.expandingView.type == .music
                        && Defaults[.sneakPeekStyles] == .inline)
                        ? 380
                        : vm.closedNotchSize.width
                            + -cornerRadiusInsets.closed.top
                )

            HStack {
                if useMusicVisualizer {
                    Rectangle()
                        .fill(
                            Defaults[.coloredSpectrogram]
                                ? Color(nsColor: musicManager.avgColor).gradient
                                : Color.gray.gradient
                        )
                        .frame(width: 50, alignment: .center)
                        .matchedGeometryEffect(id: "spectrum", in: albumArtNamespace)
                        .mask {
                            AudioSpectrumView(isPlaying: $musicManager.isPlaying,
                                              bundleIdentifier: musicManager.bundleIdentifier)
                                .frame(width: 16, height: 12)
                        }
                } else {
                    LottieAnimationContainer()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(
                width: max(
                    0,
                    vm.effectiveClosedNotchHeight - 12
                        + gestureProgress / 2
                ),
                height: max(
                    0,
                    vm.effectiveClosedNotchHeight - 12
                ),
                alignment: .center
            )
        }
        .frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    /// Music and a running timer at once: album art on the left as usual,
    /// and the visualizer shares the right side with the timer's readout,
    /// widening the notch rather than dropping either one.
    func MusicAndTimerLiveActivity() -> some View {
        let side = max(0, vm.effectiveClosedNotchHeight - 12)
        return HStack {
            HStack(spacing: 6) {
                Image(nsImage: musicManager.albumArt)
                    .resizable()
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed))
                    .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace)
                    .frame(width: side, height: side)

                Group {
                    if useMusicVisualizer {
                        Rectangle()
                            .fill(Defaults[.coloredSpectrogram]
                                ? Color(nsColor: musicManager.avgColor).gradient
                                : Color.gray.gradient)
                            .matchedGeometryEffect(id: "spectrum", in: albumArtNamespace)
                            .mask {
                                AudioSpectrumView(isPlaying: $musicManager.isPlaying,
                                                  bundleIdentifier: musicManager.bundleIdentifier)
                                    .frame(width: 16, height: 12)
                            }
                    } else {
                        LottieAnimationContainer()
                    }
                }
                .frame(width: side, height: side)
            }

            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width + -cornerRadiusInsets.closed.top)

            closedTimerText()
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: side * 2 + 6, alignment: .center)
        }
        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
    }

    /// The timer ending soonest (or the stopwatch), and "+1", "+2" for any
    /// others running.
    private func closedTimerText() -> Text {
        let readout = timerManager.closedReadout(at: timerManager.now)
        let clock = Text(TimerManager.clockString(from: readout.seconds))
        guard readout.othersRunning > 0 else { return clock }
        return clock + Text(" +\(readout.othersRunning)").font(.system(size: 9, weight: .semibold))
    }

    @ViewBuilder
    func TimerLiveActivity() -> some View {
        HStack {
            Image(systemName: timerManager.closedReadout(at: timerManager.now).isStopwatch ? "stopwatch.fill" : "timer")
                .font(.system(size: max(0, vm.effectiveClosedNotchHeight - 12) * 0.55))
                .foregroundStyle(.white)
                .frame(
                    width: max(0, vm.effectiveClosedNotchHeight - 12),
                    height: max(0, vm.effectiveClosedNotchHeight - 12)
                )

            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width - 20)

            closedTimerText()
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: max(0, vm.effectiveClosedNotchHeight - 12) + 40, alignment: .center)
                .offset(x: timerReadoutEdgeNudge)
        }
        .frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    var dragDetector: some View {
        if Defaults[.boringShelf] && vm.notchState == .closed {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $vm.dragDetectorTargeting) { providers in
            vm.dropEvent = true
            ShelfStateViewModel.shared.load(providers)
            return true
        }
        } else {
            EmptyView()
        }
    }

    private func doOpen() {
        // open() wraps its own state changes in animationLibrary.panelAnimation.
        vm.open()
    }

    /// With music and a timer sharing the closed notch, the half the cursor
    /// is over decides which one opens: left for music, right for the timer.
    private var showsMusicAndTimer: Bool {
        timerManager.isAnythingRunning && !coordinator.expandingView.show && vm.notchState == .closed
            && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed
    }

    /// Only for a hover or click on the notch itself — other opens (a
    /// finished timer, a file dropped on the shelf) pick their own tab.
    private func doOpenFromPointer() {
        if showsMusicAndTimer {
            coordinator.currentView = cursorOnRight ? .timer : .home
        } else if timerManager.justFinished != nil
            && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled
        {
            // A finished timer leaves the notch parked on the Timer tab;
            // with music going, reaching for the notch means the music.
            coordinator.currentView = .home
        }
        doOpen()
    }

    // MARK: - Tab keys

    /// Listens for 1–9 while the pointer is over the open notch, which
    /// keeps the keyboard the whole time, on every tab. The app you were in
    /// gets it back when the pointer leaves.
    private func updateTabKeys() {
        let wantsKeys = isHovering && vm.notchState == .open
        if wantsKeys, tabKeyMonitor == nil {
            tabKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { key in
                handleTabKey(key) ? nil : key
            }
        } else if !wantsKeys, let monitor = tabKeyMonitor {
            NSEvent.removeMonitor(monitor)
            tabKeyMonitor = nil
        }

        if wantsKeys {
            tabKeysHaveFocus = true
            // After a tab or card that held the keyboard has given it back;
            // not from another of our windows, like Settings.
            DispatchQueue.main.async {
                guard tabKeysHaveFocus, isHovering, vm.notchState == .open,
                      NSApp.keyWindow == nil else { return }
                NotchKeyboardFocus.begin(holdsNotchOpen: false)
            }
        } else if tabKeysHaveFocus {
            tabKeysHaveFocus = false
            // A field being typed into keeps it until it's done.
            if !NotchKeyboardFocus.holdsNotchOpen { NotchKeyboardFocus.end() }
        }
    }

    /// 1–5 the tabs, 6 and up the header buttons on the right, in the
    /// order shown. Not while a field is being typed into, like the timer's
    /// own time.
    private func handleTabKey(_ key: NSEvent) -> Bool {
        guard key.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              !NotchKeyboardFocus.holdsNotchOpen,
              !(NSApp.keyWindow?.firstResponder is NSText),
              let digit = key.charactersIgnoringModifiers.flatMap({ Int($0) }),
              digit >= 1 else { return false }
        if digit <= tabs.count {
            withAnimation(.smooth) { coordinator.currentView = tabs[digit - 1].view }
            return true
        }
        let buttons = headerButtonActions
        guard digit - tabs.count <= buttons.count else { return false }
        buttons[digit - tabs.count - 1]()
        return true
    }

    /// What the header's right-hand buttons do, left to right, matching
    /// which of them BoringHeader shows.
    private var headerButtonActions: [() -> Void] {
        var actions: [() -> Void] = [{ vm.toggleVolumeView() }]
        if Defaults[.showLyricsButton] && Defaults[.enableLyrics] { actions.append { vm.toggleLyricsView() } }
        if Defaults[.showMirror] { actions.append { vm.toggleCameraPreview() } }
        if Defaults[.settingsIconInNotch] { actions.append { SettingsWindowController.shared.showWindow() } }
        return actions
    }

    // MARK: - Hover Management

    /// An app is full screen here and "Full screen behavior" hides the notch
    /// for it: the closed notch stays shut, so the top of the screen belongs
    /// to the app.
    private var isOffForFullScreen: Bool {
        vm.hideOnClosed && vm.notchState == .closed
    }

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        if hovering && isOffForFullScreen { return }
        hoverTask?.cancel()
        
        if hovering {
            withAnimation(animationSpring) {
                isHovering = true
            }
            
            acknowledgeTimerFinish()

            if vm.notchState == .closed && Defaults[.enableHaptics] {
                haptics.toggle()
            }
            
            guard vm.notchState == .closed,
                  !coordinator.sneakPeek.show,
                  Defaults[.openNotchOnHover] else { return }
            
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    guard self.vm.notchState == .closed,
                          self.isHovering,
                          !self.coordinator.sneakPeek.show else { return }
                    
                    self.doOpenFromPointer()
                }
            }
        } else {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    withAnimation(animationSpring) {
                        self.isHovering = false
                    }

                    // SwiftUI's hover tracking follows this view's *frame*,
                    // which shrinks in real time as a tab's extra content
                    // (e.g. the clipboard collapsing) animates back down. If
                    // the cursor sits anywhere in the space that frame just
                    // vacated, that reads as a mouse-exit even though the
                    // cursor never moved — closing the whole notch off a
                    // shrink, not a real hover-out. Re-checking against the
                    // actual cursor position (which accounts for that extra
                    // height) catches the false exit before acting on it.
                    self.closeWhenCursorLeaves()
                }
            }
        }
    }

    /// Closes once the cursor has been outside the notch for the Close delay
    /// setting. Coming back cancels the task (hover), so the wait starts over
    /// on the next exit. While a popover or share picker is up it keeps waiting.
    private func closeWhenCursorLeaves(startedAt start: Date = .now) {
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard vm.notchState == .open else { return }
                // Typing in the notch (an event, a timer length) keeps it open.
                let isBlocked = vm.isBatteryPopoverActive || vm.isResizingNotch
                    || SharingStateManager.shared.preventNotchClose
                    || NotchKeyboardFocus.holdsNotchOpen
                let isOutsideLongEnough = Date.now.timeIntervalSince(start) >= Defaults[.closeDelay]
                if !isBlocked && !vm.isMouseHovering() && isOutsideLongEnough {
                    vm.close()
                } else {
                    closeWhenCursorLeaves(startedAt: start)
                }
            }
        }
    }

    // MARK: - Gesture Handling

    private func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed, !isOffForFullScreen else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20
        }

        if translation > Defaults[.gestureSensitivity] {
            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
            doOpen()
        }
    }

    /// Two-finger horizontal swipe over the open notch switches tabs. The
    /// panel can never become key, so a keyboard shortcut would either need
    /// Accessibility permission or have to steal focus from whatever is being
    /// typed in; a scroll gesture needs neither.
    private func handleSideGesture(step: Int, phase: NSEvent.Phase) {
        guard vm.notchState == .open,
              !vm.isHoveringCalendar,
              !vm.isHoveringShelfRow,
              phase == .began else { return }

        let order = tabs.map(\.view)
        guard let index = order.firstIndex(of: coordinator.currentView) else { return }

        // Stops at the ends rather than wrapping, so a swipe never lands
        // somewhere across the whole row from where it started.
        let destination = min(max(index + step, 0), order.count - 1)
        guard destination != index else { return }

        if Defaults[.enableHaptics] {
            haptics.toggle()
        }
        withAnimation(animationSpring) {
            coordinator.currentView = order[destination]
        }
    }

    private func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .open && !vm.isHoveringCalendar else { return }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20
        }

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            if !SharingStateManager.shared.preventNotchClose { 
                gestureProgress = .zero
                vm.close()
            }

            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
        }
    }
}

struct FullScreenDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let onDrop: () -> Void

    func dropEntered(info _: DropInfo) {
        isTargeted = true
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
    }

    func performDrop(info _: DropInfo) -> Bool {
        isTargeted = false
        onDrop()
        return true
    }

}

struct GeneralDropTargetDelegate: DropDelegate {
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        return false
    }
}

#Preview {
    let vm = BoringViewModel()
    vm.open()
    return ContentView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}

/// Holds the pointer as the plain arrow anywhere inside the notch.
///
/// Nothing here asks for a different cursor, but AppKit supplies its own
/// without being asked — an I-beam over anything drawn as text, a resize
/// cursor near a window edge — and it reasserts them as the pointer moves.
/// So the arrow can't simply be set once; it has to be claimed for the whole
/// area and set again on every cursor update.
///
/// The view never takes part in hit testing, so buttons and the scrubber
/// underneath keep receiving their clicks as normal.
struct CursorLock: NSViewRepresentable {
    /// A view inside the notch that wants its own cursor (the calendar's
    /// resize arrows) sets this while the pointer is over it.
    static private(set) var cursorOverride: ((NSEvent) -> NSCursor)?
    private static weak var overrideOwner: AnyObject?

    /// Takes the cursor for `owner` until it releases it.
    static func claim(_ owner: AnyObject, cursor: @escaping (NSEvent) -> NSCursor) {
        overrideOwner = owner
        cursorOverride = cursor
    }

    /// Hands the cursor back, unless another view has claimed it since:
    /// moving between two such views can deliver the enter before the exit.
    static func release(_ owner: AnyObject) {
        guard overrideOwner === owner else { return }
        overrideOwner = nil
        cursorOverride = nil
    }

    func makeNSView(context: Context) -> NSView {
        LockedCursorView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class LockedCursorView: NSView {
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .arrow)
        }

        override func cursorUpdate(with event: NSEvent) {
            (CursorLock.cursorOverride?(event) ?? .arrow).set()
        }

        override func mouseMoved(with event: NSEvent) {
            (CursorLock.cursorOverride?(event) ?? .arrow).set()
        }

        override func mouseEntered(with event: NSEvent) {
            (CursorLock.cursorOverride?(event) ?? .arrow).set()
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero,
                    options: [.activeAlways, .inVisibleRect, .cursorUpdate, .mouseEnteredAndExited, .mouseMoved],
                    owner: self
                )
            )
        }

        // Clicks belong to whatever is underneath.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

extension Notification.Name {
    static let timerFinishAcknowledged = Notification.Name("timerFinishAcknowledged")
}
