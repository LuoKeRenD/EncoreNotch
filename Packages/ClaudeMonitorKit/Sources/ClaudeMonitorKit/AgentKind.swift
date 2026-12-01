import Foundation

/// The coding agents whose sessions can be monitored.
public enum AgentKind: String, CaseIterable, Sendable {
    case claude
    case codex
    case antigravity

    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        }
    }

    /// Tools that ask the user a question rather than for permission.
    public static let questionTools: Set<String> = ["AskUserQuestion", "request_user_input", "ask_question"]
}
