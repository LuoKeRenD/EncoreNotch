//
//  ContentView.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan Goswami  on 02/08/24
//  Modified by Richard Kunkli on 24/08/2024.
//

import ClaudeMonitorKit
import Combine
import Defaults
import KeyboardShortcuts
import LyricsKit
import SwiftUI
import SwiftUIIntrospect

@MainActor
struct ContentView: View {
    @EnvironmentObject var vm: BoringViewModel

    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var claudeMonitor = ClaudeMonitor.app
    @ObservedObject var codexMonitor = ClaudeMonitor.codex
    @ObservedObject var antigravityMonitor = ClaudeMonitor.antigravity
    @ObservedObject var clawdStage = ClawdStage.shared
    @Default(.claudeMusicIndicator) var claudeMusicIndicator
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false
    @State private var anyDropDebounceTask: Task<Void, Never>?


    @State private var haptics: Bool = false
    @State private var openedForApproval = false

    @Namespace var albumArtNamespace

    @Default(.useMusicVisualizer) var useMusicVisualizer

    @Default(.showNotHumanFace) var showNotHumanFace
    @Default(.enableLyrics) var lyricsEnabled
    @Default(.showLyricsInClosedNotch) var closedLyricsEnabled
    @Default(.externalDisplayStyle) var externalDisplayStyle
    @Default(.dynamicIslandTopMargin) var dynamicIslandTopMargin
    @Default(.dynamicIslandInlineCenter) var dynamicIslandInlineCenter
    @ObservedObject var lyrics = LyricsController.app

    // Shared interactive spring for movement/resizing to avoid conflicting animations
    private let animationSpring = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)

    private let extendedHoverPadding: CGFloat = 30
    private let zeroHeightHoverPadding: CGFloat = 10

    private var currentScreenUUID: String? {
        vm.screenUUID ?? coordinator.selectedScreenUUID
    }

    private var isDynamicIslandMode: Bool {
        _ = externalDisplayStyle
        return shouldUseDynamicIslandMode(for: currentScreenUUID)
    }

    private var pillTopOffset: CGFloat {
        isDynamicIslandMode ? max(0, dynamicIslandTopMargin) : 0
    }

    private var usesInlineCenterContent: Bool {
        isDynamicIslandMode && dynamicIslandInlineCenter
    }

    private var showsStandardSneakPeek: Bool {
        coordinator.sneakPeek.show
            && coordinator.sneakPeek.type == .music
            && vm.notchState == .closed
            && !vm.hideOnClosed
            && Defaults[.sneakPeekStyles] == .standard
    }

    private var showsBottomClawdCaption: Bool {
        showsClawdCaption && !usesInlineCenterContent
    }

    private var showsBottomClosedLyric: Bool {
        showsClosedLyric && !usesInlineCenterContent
    }

    private var showsBottomStandardSneakPeek: Bool {
        showsStandardSneakPeek && !usesInlineCenterContent
    }

    private var isClosedVerticallyExpanded: Bool {
        showsBottomClawdCaption || showsBottomClosedLyric || showsBottomStandardSneakPeek
    }

    private var currentPillCornerRadius: CGFloat {
        if vm.notchState == .open {
            return dynamicIslandPillCornerRadiusInsets.opened
        }
        if isClosedVerticallyExpanded {
            return dynamicIslandPillCornerRadiusInsets.closedExpanded
        }
        return max(vm.effectiveClosedNotchHeight / 2, dynamicIslandPillCornerRadiusInsets.closed)
    }

    private var currentPillShape: DynamicIslandPillShape {
        DynamicIslandPillShape(cornerRadius: currentPillCornerRadius)
    }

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

    private var resolvedClipShape: AnyShape {
        isDynamicIslandMode ? AnyShape(currentPillShape) : AnyShape(currentNotchShape)
    }

    /// Keeps paused music visible on the island for `waitInterval` (default 5s)
    /// when no coding agent needs the island; if an agent is active, yield immediately.
    private var showsPausedMusicLinger: Bool {
        !musicManager.isPlaying && !musicManager.isPlayerIdle && clawdPhase == .none
    }

    private var showsClosedMusicActivity: Bool {
        musicManager.isPlaying || showsPausedMusicLinger
    }

    private var showsClosedLyric: Bool {
        guard !showsClawdCaption, lyricsEnabled, closedLyricsEnabled, vm.notchState == .closed, !vm.hideOnClosed,
              !coordinator.sneakPeek.show, showsClosedMusicActivity,
              case .loaded(.synced) = lyrics.status
        else { return false }
        return true
    }

    /// The agent the closed island shows: whichever most needs attention,
    /// breaking ties in Claude Code -> Codex -> Antigravity order.
    private var displayedAgent: AgentKind {
        let candidates: [(AgentKind, Int)] = [
            (.claude, clawdStage.phase(for: claudeMonitor).priority),
            (.codex, clawdStage.phase(for: codexMonitor).priority),
            (.antigravity, clawdStage.phase(for: antigravityMonitor).priority),
        ]
        return candidates.max { lhs, rhs in lhs.1 < rhs.1 }?.0 ?? .claude
    }

    private var displayedMonitor: ClaudeMonitor {
        switch displayedAgent {
        case .claude: return claudeMonitor
        case .codex: return codexMonitor
        case .antigravity: return antigravityMonitor
        }
    }

    /// The state of the session most in need of attention.
    private var closedClaudeState: ClaudeSessionState {
        displayedMonitor.sessions.first?.state ?? .waitingForInput
    }

    private var clawdPhase: ClawdPhase {
        clawdStage.phase(for: displayedMonitor)
    }

    private var pendingApprovalCount: Int {
        claudeMonitor.pendingApprovals.count + codexMonitor.pendingApprovals.count + antigravityMonitor.pendingApprovals.count
    }

    private var showsClosedClaudeIndicator: Bool {
        !coordinator.expandingView.show && vm.notchState == .closed && clawdPhase != .none && !vm.hideOnClosed
    }

    /// A request or a finished session grows the island and names it below the notch.
    private var showsClawdCaption: Bool {
        showsClosedClaudeIndicator && clawdPhase.isAnnouncing
    }

    /// With the spinner chosen for music, announcements take the whole island.
    private var clawdTakesWholeIsland: Bool {
        showsClawdCaption && claudeMusicIndicator == .spinner
    }

    private var clawdUnit: CGFloat {
        ClawdTiming.unit(forRowHeight: vm.effectiveClosedNotchHeight)
    }

    /// The black gap the hardware notch sits in, as the music layout has it.
    private var musicNotchGap: CGFloat {
        vm.closedNotchSize.width - cornerRadiusInsets.closed.top
    }

    private var clawdSpriteHeight: CGFloat {
        CGFloat(ClawdScript.rows) * clawdUnit
    }


    /// Requests in the Claude tab get a taller notch.
    private var wantsTallClaudeView: Bool {
        vm.notchState == .open && coordinator.currentView == .claude && pendingApprovalCount > 0
    }

    private func updateOpenHeight() {
        guard vm.notchState == .open else { return }
        let height = wantsTallClaudeView ? claudeRequestNotchHeight : openNotchSize.height
        guard vm.notchSize.height != height else { return }
        withAnimation(animationSpring) {
            vm.notchSize.height = height
        }
    }

    /// The script for a slot-sized Clawd.
    private func clawdSlotScript(placesSpectrum: Bool) -> ClawdScript {
        switch clawdPhase {
        case .attention(let question): return .alert(question: question)
        case .celebrating: return .celebrate(placesSpectrum ? .spectrum : .asterisk)
        case .working(typing: false): return .idle
        case .working, .none: return .typing
        }
    }

    private var computedChinWidth: CGFloat {
        var chinWidth: CGFloat = vm.closedNotchSize.width

        if (!coordinator.expandingView.show || coordinator.expandingView.type == .music)
            && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        } else if showsClosedClaudeIndicator {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        } else if !coordinator.expandingView.show && vm.notchState == .closed
            && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace]
            && !vm.hideOnClosed
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        }

        return chinWidth
    }

    private var notchHorizontalPadding: CGFloat {
        if isDynamicIslandMode {
            return vm.notchState == .open ? 6 : 12
        }
        return vm.notchState == .open
            ? (Defaults[.cornerRadiusScaling] ? cornerRadiusInsets.opened.top : cornerRadiusInsets.opened.bottom)
            : cornerRadiusInsets.closed.bottom
    }

    var body: some View {
        let targetWindowSize = notchWindowSize(for: currentScreenUUID)
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout()
                    .frame(alignment: .top)
                    .padding(.horizontal, notchHorizontalPadding)
                    .padding(.top, (isDynamicIslandMode && vm.notchState == .open) ? 4 : 0)
                    .padding([.horizontal, .bottom], vm.notchState == .open ? 12 : 0)
                    .background(.black)
                    .clipShape(resolvedClipShape)
                    .overlay(alignment: .top) {
                        if !isDynamicIslandMode {
                            Rectangle()
                                .fill(.black)
                                .frame(height: 1)
                                .padding(.horizontal, topCornerRadius)
                        }
                    }
                    .overlay {
                        if isDynamicIslandMode && !showsClawdCaption {
                            currentPillShape
                                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay {
                        // A grown island is easy to miss under a lyric line, so it also flashes.
                        if showsClawdCaption {
                            PulsingOutline(
                                cornerRadius: isDynamicIslandMode ? currentPillCornerRadius : cornerRadiusInsets.closed.bottom,
                                color: clawdPhase == .celebrating
                                    ? Color(red: 0.3, green: 0.85, blue: 0.45)
                                    : Color(red: 1, green: 0.76, blue: 0.2),
                                isDynamicIslandMode: isDynamicIslandMode
                            )
                            // In standard notch mode, the black body sits inside the flared top corners.
                            .padding(.horizontal, isDynamicIslandMode ? 0 : topCornerRadius)
                        }
                    }
                    .shadow(
                        color: Defaults[.enableShadow]
                            ? (isDynamicIslandMode
                                ? .black.opacity(vm.notchState == .open || isHovering ? 0.65 : 0.35)
                                : ((vm.notchState == .open || isHovering) ? .black.opacity(0.7) : .clear))
                            : .clear,
                        radius: (Defaults[.enableShadow] && (isDynamicIslandMode || vm.notchState == .open || isHovering))
                            ? (isDynamicIslandMode
                                ? ((vm.notchState == .open || isHovering) ? 10 : 5)
                                : (Defaults[.cornerRadiusScaling] ? 6 : 4))
                            : 0
                    )
                    .padding(
                        .bottom,
                        vm.effectiveClosedNotchHeight == 0 ? 10 : 0
                    )
                
                mainLayout
                    .frame(height: vm.notchState == .open ? vm.notchSize.height : nil)
                    .conditionalModifier(true) { view in
                        let openAnimation = Animation.spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
                        let closeAnimation = Animation.spring(response: 0.45, dampingFraction: 1.0, blendDuration: 0)
                        
                        return view
                            .animation(vm.notchState == .open ? openAnimation : closeAnimation, value: vm.notchState)
                            .animation(animationSpring, value: clawdPhase)
                    }
                    .contentShape(resolvedClipShape)
                    .onHover { hovering in
                        handleHover(hovering)
                    }
                    .onTapGesture {
                        if case .attention = clawdPhase, vm.notchState == .closed {
                            coordinator.currentView = .claude
                            openedForApproval = true
                        }
                        doOpen()
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .sharingDidFinish)) { _ in
                        if vm.notchState == .open && !isHovering {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if self.vm.notchState == .open && !self.isHovering && !SharingStateManager.shared.preventNotchClose {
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
                    .sensoryFeedback(.alignment, trigger: haptics)
                    .contextMenu {
                        if lyricsEnabled && (musicManager.isPlaying || !musicManager.isPlayerIdle) {
                            Button("Edit Lyrics…") {
                                DispatchQueue.main.async {
                                    LyricsEditorWindowController.shared.show()
                                }
                            }
                            if lyrics.hasUserLyrics {
                                Button("Remove My Lyrics") {
                                    lyrics.removeUserLyrics()
                                }
                            }
                            Divider()
                        }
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
                    .padding(.horizontal, isDynamicIslandMode ? dynamicIslandShadowInset : 0)
                    .padding(.top, pillTopOffset)
                    .padding(.bottom, isDynamicIslandMode ? dynamicIslandShadowInset : 0)
                if vm.chinHeight > 0 {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: computedChinWidth, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, isDynamicIslandMode ? 0 : 8)
        .frame(maxWidth: targetWindowSize.width, maxHeight: targetWindowSize.height, alignment: .top)
        .compositingGroup()
        .background(dragDetector)
        .preferredColorScheme(.dark)
        .environmentObject(vm)
        .onChange(of: pendingApprovalCount) { previous, count in
            handleApprovalCountChange(from: previous, to: count)
        }
        .onChange(of: wantsTallClaudeView) { updateOpenHeight() }
        .onChange(of: vm.notchState) { updateOpenHeight() }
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
    }

    @ViewBuilder
    func NotchLayout() -> some View {
        VStack(alignment: .leading) {
            VStack(alignment: .leading) {
                if (!coordinator.expandingView.show || coordinator.expandingView.type == .music) && vm.notchState == .closed && showsClosedMusicActivity && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed {
                    if clawdTakesWholeIsland {
                        ClawdWholeIsland()
                    } else {
                        MusicLiveActivity()
                            .frame(alignment: .center)
                    }
                } else if showsClosedClaudeIndicator {
                    ClaudeClosedIndicator()
                } else if !coordinator.expandingView.show && vm.notchState == .closed && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace] && !vm.hideOnClosed {
                    BoringFaceAnimation()
                } else if vm.notchState == .open {
                    BoringHeader()
                        .frame(height: max(24, vm.effectiveClosedNotchHeight))
                } else {
                    Rectangle().fill(.clear).frame(width: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
                }

                if showsBottomClawdCaption, let caption = clawdPhase.caption(for: displayedAgent) {
                    ClawdCaption(caption, agent: displayedAgent)
                }

                if showsBottomClosedLyric {
                    ClosedNotchLyricLine()
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                        .opacity(musicManager.isPlaying ? 1 : 0.45)
                        .animation(.easeInOut(duration: 0.25), value: musicManager.isPlaying)
                }

                // Old sneak peek music
                if showsBottomStandardSneakPeek {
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
              .conditionalModifier(isClosedVerticallyExpanded) { view in
                  view
                      .fixedSize()
              }
              .zIndex(2)
            if vm.notchState == .open {
                VStack {
                    switch coordinator.currentView {
                    case .home:
                        NotchHomeView(albumArtNamespace: albumArtNamespace)
                    case .shelf:
                        ShelfView()
                    case .claude:
                        ClaudeSessionsView()
                    }
                }
                .transition(
                    .scale(scale: 0.8, anchor: .top)
                    .combined(with: .opacity)
                    .animation(.smooth(duration: 0.35))
                )
                .zIndex(1)
                .allowsHitTesting(vm.notchState == .open)
            }
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $vm.generalDropTargeting))
    }

    /// The closed island's slots match the music layout: artwork, gap, spectrum.
    /// The mascot takes the artwork's place, mirroring where it sits in the
    /// spectrum's slot, and the status mark takes the spectrum's place.
    private struct ClosedSlots {
        let side: CGFloat
        let gap: CGFloat
        /// How far the mascot's canvas is wider than a slot; it overhangs both sides evenly.
        let overhang: CGFloat
        static let spacing: CGFloat = 8
        var width: CGFloat { side + Self.spacing + gap + Self.spacing + side }
    }

    private var closedSlots: ClosedSlots {
        let side = max(0, vm.effectiveClosedNotchHeight - 12)
        let canvas = CGFloat(ClawdScript.typing.slotColumns) * clawdUnit
        return ClosedSlots(side: side, gap: musicNotchGap, overhang: max(0, canvas - side))
    }

    @ViewBuilder
    func ClaudeClosedIndicator() -> some View {
        let slots = closedSlots
        HStack(spacing: ClosedSlots.spacing) {
            if clawdPhase == .celebrating {
                // The mascot finishes and takes the status mark with it. The stage
                // overhangs evenly so the mascot starts where it sat in its slot.
                ZStack {
                    AgentMascot(agent: displayedAgent, script: .celebrate(.asterisk), unit: clawdUnit, slotWidth: slots.side + slots.overhang)
                        .frame(width: slots.width + slots.overhang, height: clawdSpriteHeight)
                        .frame(width: slots.width)
                    if usesInlineCenterContent, showsClawdCaption, let caption = clawdPhase.caption(for: displayedAgent) {
                        InlineClawdCaption(caption, agent: displayedAgent)
                            .frame(width: slots.gap)
                    }
                }
            } else {
                let script = clawdSlotScript(placesSpectrum: false)
                AgentMascot(agent: displayedAgent, script: script, unit: clawdUnit)
                    .frame(width: CGFloat(script.slotColumns) * clawdUnit, height: clawdSpriteHeight)
                    .frame(width: slots.side)
                Rectangle()
                    .fill(.black)
                    .frame(width: slots.gap)
                    .overlay {
                        if usesInlineCenterContent, showsClawdCaption, let caption = clawdPhase.caption(for: displayedAgent) {
                            InlineClawdCaption(caption, agent: displayedAgent)
                        }
                    }
                AgentIndicator(agent: displayedAgent, state: closedClaudeState, size: 15)
                    .frame(width: slots.side, height: slots.side)
            }
        }
        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
    }

    /// Music is playing with the status mark chosen: the mascot takes the whole island to announce.
    @ViewBuilder
    func ClawdWholeIsland() -> some View {
        let slots = closedSlots
        HStack(spacing: ClosedSlots.spacing) {
            if clawdPhase == .celebrating {
                // The mascot finishes, and the spectrum takes the status mark's place.
                ZStack(alignment: .trailing) {
                    ClawdPlacedSpectrum(prop: .swap, islandGrowth: 0)
                    AgentMascot(agent: displayedAgent, script: .celebrate(.swap), unit: clawdUnit, slotWidth: slots.side + slots.overhang)
                        .frame(width: slots.width + slots.overhang, height: clawdSpriteHeight)
                        .frame(width: slots.width)
                    if usesInlineCenterContent, showsClawdCaption, let caption = clawdPhase.caption(for: displayedAgent) {
                        InlineClawdCaption(caption, agent: displayedAgent)
                            .frame(width: slots.gap)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            } else {
                let stage = slots.side + ClosedSlots.spacing + slots.gap
                ZStack(alignment: .trailing) {
                    AgentMascot(agent: displayedAgent, script: .enterThenAlert(question: clawdPhase == .attention(question: true)), unit: clawdUnit)
                        .frame(width: stage + slots.overhang, height: clawdSpriteHeight)
                        .frame(width: stage)
                    if usesInlineCenterContent, showsClawdCaption, let caption = clawdPhase.caption(for: displayedAgent) {
                        InlineClawdCaption(caption, agent: displayedAgent)
                            .frame(width: slots.gap)
                    }
                }
                // Waiting for an answer, so it holds still.
                AgentIndicator(agent: displayedAgent, state: closedClaudeState, size: 15)
                    .frame(width: slots.side, height: slots.side)
            }
        }
        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
    }

    /// The music spectrum as the closed notch shows it, revealed when Clawd sets it down.
    ///
    /// The island grows symmetrically, so its right edge sits `islandGrowth / 2`
    /// further out than it will once Clawd leaves. Shifting by that much puts the
    /// spectrum exactly where it stays when the island shrinks back.
    @ViewBuilder
    func ClawdPlacedSpectrum(prop: ClawdProp, islandGrowth: CGFloat) -> some View {
        let side = max(0, vm.effectiveClosedNotchHeight - 12)
        if useMusicVisualizer, let delay = ClawdTiming.spectrumAppears(for: prop, agent: displayedAgent) {
            DelayedReveal(delay: delay) {
                Rectangle()
                    .fill(
                        Defaults[.coloredSpectrogram]
                            ? Color(nsColor: musicManager.avgColor).gradient
                            : Color.gray.gradient
                    )
                    .frame(width: 50, alignment: .center)
                    .mask {
                        AudioSpectrumView(isPlaying: $musicManager.isPlaying)
                            .frame(width: 16, height: 12)
                    }
            }
            .frame(width: side, height: side)
            .offset(x: -islandGrowth / 2)
        }
    }

    /// Clawd's captions stay orange. Codex and Antigravity match their mascots:
    /// yellow while waiting for you, green once a task completes.
    func ClawdCaption(_ text: String, agent: AgentKind) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(agent == .claude
                ? Color(red: 0.95, green: 0.62, blue: 0.48)
                : Color(nsColor: clawdPhase == .celebrating ? codexGreen : codexYellow))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 6)
            .transition(.opacity)
    }

    /// Compact centered caption rendered inside the Dynamic Island pill without vertical expansion.
    func InlineClawdCaption(_ text: String, agent: AgentKind) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .foregroundStyle(agent == .claude
                ? Color(red: 0.95, green: 0.62, blue: 0.48)
                : Color(nsColor: clawdPhase == .celebrating ? codexGreen : codexYellow))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .truncationMode(.tail)
            .padding(.horizontal, 4)
            .transition(.opacity)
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
    func ClosedArtworkPlaybackState() -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed)
                .fill(.black.opacity(musicManager.isPlaying ? 0.4 : 0.65))

            if musicManager.isPlaying {
                Rectangle()
                    .fill(.white)
                    .mask {
                        AudioSpectrumView(isPlaying: $musicManager.isPlaying)
                            .frame(width: 14, height: 11)
                    }
            } else {
                Image(systemName: "pause.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
    }

    @ViewBuilder
    func MusicLiveActivity() -> some View {
        HStack(spacing: ClosedSlots.spacing) {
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
                .overlay {
                    // The spectrum slot belongs to Claude, so the artwork shows playback.
                    if clawdPhase != .none {
                        ClosedArtworkPlaybackState()
                    }
                }

            Rectangle()
                .fill(.black)
                .overlay {
                    if coordinator.expandingView.show
                        && coordinator.expandingView.type == .music
                        && Defaults[.sneakPeekStyles] == .inline
                    {
                        HStack(alignment: .top) {
                            MarqueeText(
                                .constant(musicManager.songTitle),
                                textColor: Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor) : Color.gray,
                                minDuration: 0.4,
                                frameWidth: 100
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
                        }
                    } else if usesInlineCenterContent {
                        if showsClawdCaption, let caption = clawdPhase.caption(for: displayedAgent) {
                            InlineClawdCaption(caption, agent: displayedAgent)
                        } else if showsStandardSneakPeek {
                            HStack(spacing: 4) {
                                Image(systemName: "music.note")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.gray)
                                GeometryReader { geo in
                                    MarqueeText(
                                        .constant(musicManager.songTitle + " - " + musicManager.artistName),
                                        textColor: Defaults[.playerColorTinting]
                                            ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6)
                                            : .gray,
                                        minDuration: 1,
                                        frameWidth: geo.size.width
                                    )
                                }
                                .frame(height: 16)
                            }
                            .padding(.horizontal, 4)
                        } else if showsClosedLyric {
                            ClosedNotchLyricLine()
                                .padding(.horizontal, 4)
                        }
                    }
                }
                .frame(
                    width: (coordinator.expandingView.show
                        && coordinator.expandingView.type == .music
                        && Defaults[.sneakPeekStyles] == .inline)
                        ? 380
                        : vm.closedNotchSize.width
                            + -cornerRadiusInsets.closed.top
                )

            HStack {
                if clawdPhase != .none {
                    if claudeMusicIndicator == .clawd {
                        let script = clawdSlotScript(placesSpectrum: true)
                        // The real spectrum appears behind Clawd, where it stays once he leaves.
                        ZStack {
                            if clawdPhase == .celebrating {
                                ClawdPlacedSpectrum(prop: .spectrum, islandGrowth: 0)
                            }
                            // Slightly wider than the slot; it overlaps the island's padding, not its width.
                            AgentMascot(agent: displayedAgent, script: script, unit: clawdUnit)
                                .frame(width: CGFloat(script.slotColumns) * clawdUnit, height: clawdSpriteHeight)
                        }
                    } else {
                        AgentIndicator(agent: displayedAgent, state: closedClaudeState, size: 15)
                    }
                } else if useMusicVisualizer {
                    Rectangle()
                        .fill(
                            Defaults[.coloredSpectrogram]
                                ? Color(nsColor: musicManager.avgColor).gradient
                                : Color.gray.gradient
                        )
                        .frame(width: 50, alignment: .center)
                        .matchedGeometryEffect(id: "spectrum", in: albumArtNamespace)
                        .mask {
                            AudioSpectrumView(isPlaying: $musicManager.isPlaying)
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
        .opacity(musicManager.isPlaying || clawdPhase != .none ? 1 : 0.45)
        .animation(.easeInOut(duration: 0.25), value: musicManager.isPlaying)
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

    private func handleApprovalCountChange(from previous: Int, to count: Int) {
        if count > previous, !vm.hideOnClosed {
            // The closed island announces the request; clicking it opens the cards.
            coordinator.currentView = .claude
        } else if count == 0, openedForApproval {
            openedForApproval = false
            if !isHovering && vm.notchState == .open {
                vm.close()
            }
        }
    }

    private func doOpen() {
        withAnimation(animationSpring) {
            vm.open()
        }
    }

    // MARK: - Hover Management

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        hoverTask?.cancel()
        
        if hovering {
            withAnimation(animationSpring) {
                isHovering = true
            }
            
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
                    
                    self.doOpen()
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
                    
                    if self.vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                        self.vm.close()
                    }
                }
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

/// Shows its content after a delay, fading in.
private struct DelayedReveal<Content: View>: View {
    let delay: TimeInterval
    @ViewBuilder let content: () -> Content
    @State private var shown = false

    var body: some View {
        content()
            .opacity(shown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.15)) { shown = true }
            }
    }
}

/// An outline that flashes while Clawd announces something. In standard notch
/// mode it follows the island's sides and bottom corners (open along the top);
/// in Dynamic Island mode it traces the entire floating pill.
private struct PulsingOutline: View {
    let cornerRadius: CGFloat
    let color: Color
    var isDynamicIslandMode: Bool = false
    @State private var bright = false

    private let lineWidth: CGFloat = 2

    var body: some View {
        Group {
            if isDynamicIslandMode {
                DynamicIslandPillShape(cornerRadius: cornerRadius)
                    .strokeBorder(color, lineWidth: lineWidth)
            } else {
                IslandOutline(bottomCornerRadius: cornerRadius, inset: lineWidth / 2)
                    .stroke(color, lineWidth: lineWidth)
            }
        }
        .opacity(bright ? 1 : 0.15)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                bright = true
            }
        }
    }
}

/// The island's sides and bottom, with the same quadratic bottom corners as
/// `NotchShape`, so an outline traces its edge. Open along the top.
private struct IslandOutline: Shape {
    let bottomCornerRadius: CGFloat
    /// Keeps a stroke of twice this width inside the island.
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let rect = CGRect(x: rect.minX + inset, y: rect.minY, width: rect.width - inset * 2, height: rect.height - inset)
        let radius = max(0, bottomCornerRadius - inset)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - radius), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
