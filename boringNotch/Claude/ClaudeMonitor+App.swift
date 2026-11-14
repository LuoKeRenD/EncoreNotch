//
//  ClaudeMonitor+App.swift
//  EncoreNotch
//

import ClaudeMonitorKit

extension ClaudeMonitor {
    @MainActor static let app = ClaudeMonitor(paths: .standard(appSupportName: "EncoreNotch"))
    @MainActor static let codex = ClaudeMonitor(paths: .standard(appSupportName: "EncoreNotch", agent: .codex))

    @MainActor static func monitor(for agent: AgentKind) -> ClaudeMonitor {
        agent == .codex ? codex : app
    }
}
