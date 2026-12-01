//
//  ClaudeMonitor+App.swift
//  EncoreNotch
//

import ClaudeMonitorKit

extension ClaudeMonitor {
    @MainActor static let app = ClaudeMonitor(paths: .standard(appSupportName: "EncoreNotch"))
    @MainActor static let codex = ClaudeMonitor(paths: .standard(appSupportName: "EncoreNotch", agent: .codex))
    @MainActor static let antigravity = ClaudeMonitor(paths: .standard(appSupportName: "EncoreNotch", agent: .antigravity))

    @MainActor static var allMonitors: [ClaudeMonitor] { [app, codex, antigravity] }

    @MainActor static func monitor(for agent: AgentKind) -> ClaudeMonitor {
        switch agent {
        case .claude: return app
        case .codex: return codex
        case .antigravity: return antigravity
        }
    }
}
