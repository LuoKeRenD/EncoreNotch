//
//  ClawdStage.swift
//  EncoreNotch
//

import ClaudeMonitorKit
import Combine
import Defaults
import Foundation
import SwiftUI

/// What the closed notch shows for Claude Code while music plays.
enum ClaudeMusicIndicator: String, CaseIterable, Identifiable, Defaults.Serializable {
    case clawd = "Clawd"
    case spinner = "Spinner"

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .clawd: return "Mascot (Clawd or Codex's ring)"
        case .spinner: return "Status mark (asterisk or dot)"
        }
    }
}

extension Defaults.Keys {
    static let claudeMusicIndicator = Key<ClaudeMusicIndicator>("claudeMusicIndicator", default: .clawd)
}

/// What Clawd is doing in the closed notch, most urgent first.
enum ClawdPhase: Equatable {
    case none
    case working(typing: Bool)
    case attention(question: Bool)
    case celebrating

    /// The island grows and shows a caption.
    var isAnnouncing: Bool {
        switch self {
        case .attention, .celebrating: return true
        case .none, .working: return false
        }
    }

    /// Which agent the island shows when both have something going on.
    var priority: Int {
        switch self {
        case .none: return 0
        case .working: return 1
        case .celebrating: return 2
        case .attention: return 3
        }
    }

    func caption(for agent: AgentKind) -> String? {
        switch (self, agent) {
        case (.attention(question: true), .claude): return String(localized: "Clawd has a question")
        case (.attention(question: false), .claude): return String(localized: "Clawd needs permission")
        case (.celebrating, .claude): return String(localized: "Clawd session complete")
        case (.attention(question: true), .codex): return String(localized: "Codex has a question")
        case (.attention(question: false), .codex): return String(localized: "Codex needs permission")
        case (.celebrating, .codex): return String(localized: "Codex task complete")
        case (.attention(question: true), .antigravity): return String(localized: "Antigravity has a question")
        case (.attention(question: false), .antigravity): return String(localized: "Antigravity needs permission")
        case (.celebrating, .antigravity): return String(localized: "Antigravity task complete")
        case (.none, _), (.working, _): return nil
        }
    }
}

/// Notices sessions finishing a turn, so the agent's mascot can celebrate.
@MainActor
final class ClawdStage: ObservableObject {
    static let shared = ClawdStage()

    @Published private(set) var celebrating: Set<AgentKind> = []

    private var previousStates: [AgentKind: [String: ClaudeSessionState]] = [:]
    private var cancellables: [AnyCancellable] = []
    private var endTasks: [AgentKind: Task<Void, Never>] = [:]

    private init() {
        for monitor in ClaudeMonitor.allMonitors {
            let agent = monitor.agent
            monitor.$sessions
                .sink { [weak self] sessions in self?.observe(sessions, of: agent) }
                .store(in: &cancellables)
        }
    }

    func phase(for monitor: ClaudeMonitor) -> ClawdPhase {
        if let firstRequest = monitor.pendingApprovals.first {
            return .attention(question: !firstRequest.questions.isEmpty || AgentKind.questionTools.contains(firstRequest.toolName))
        }
        for session in monitor.sessions {
            if case .waitingForApproval(let tool) = session.state {
                return .attention(question: tool.map(AgentKind.questionTools.contains) ?? false)
            }
        }
        if celebrating.contains(monitor.agent) { return .celebrating }
        switch monitor.activity {
        case .working: return .working(typing: true)
        case .needsAttention: return .working(typing: false)
        case .none: return .none
        }
    }

    private func observe(_ sessions: [ClaudeSession], of agent: AgentKind) {
        var finished = false
        let previousStates = previousStates[agent] ?? [:]
        for session in sessions where !session.lastTurnInterrupted {
            guard session.state == .waitingForInput, let previous = previousStates[session.id] else { continue }
            switch previous {
            case .working, .compacting, .waitingForApproval: finished = true
            case .waitingForInput, .failed: break
            }
        }
        self.previousStates[agent] = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.state) })
        if finished { celebrate(agent) }
    }

    private func celebrate(_ agent: AgentKind) {
        endTasks[agent]?.cancel()
        celebrating.insert(agent)
        endTasks[agent] = Task { [weak self] in
            let duration: TimeInterval = switch agent {
            case .claude: ClawdTiming.celebration
            case .codex: CodexTiming.celebration
            case .antigravity: AntigravityTiming.celebration
            }
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.celebrating.remove(agent)
        }
    }
}
