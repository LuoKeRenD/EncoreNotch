//
//  AgentViews.swift
//  EncoreNotch
//

import ClaudeMonitorKit
import SwiftUI

/// The agent's mascot: Clawd for Claude Code, the ">_" ring for Codex, or the
/// sculpted arch mark for Antigravity.
struct AgentMascot: View {
    let agent: AgentKind
    let script: ClawdScript
    let unit: CGFloat
    var slotWidth: CGFloat = 0

    var body: some View {
        switch agent {
        case .claude: ClawdSprite(script: script, unit: unit, slotWidth: slotWidth)
        case .codex: CodexSprite(script: script, unit: unit, slotWidth: slotWidth)
        case .antigravity: AntigravitySprite(script: script, unit: unit, slotWidth: slotWidth)
        }
    }
}

/// The agent's small status mark: Claude Code's asterisk, Codex's dot, or Antigravity's spark.
struct AgentIndicator: View {
    let agent: AgentKind
    let state: ClaudeSessionState
    var size: CGFloat = 13

    var body: some View {
        switch agent {
        case .claude: ClaudeSpinner(state: state, size: size)
        case .codex: CodexDot(state: state, size: size)
        case .antigravity: AntigravitySpark(state: state, size: size)
        }
    }
}

extension ClawdTiming {
    /// When the real spectrum takes its place, for whichever mascot puts it there.
    static func spectrumAppears(for prop: ClawdProp, agent: AgentKind) -> TimeInterval? {
        switch agent {
        case .claude: return spectrumAppears(for: prop)
        case .codex: return CodexTiming.spectrumAppears(for: prop)
        case .antigravity: return AntigravityTiming.spectrumAppears(for: prop)
        }
    }
}
