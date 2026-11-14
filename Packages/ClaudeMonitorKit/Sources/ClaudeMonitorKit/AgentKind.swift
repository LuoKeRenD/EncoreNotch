import Foundation

/// The coding agents whose sessions can be monitored. Both use the same hook
/// events and decision format; they differ in where hooks are configured.
public enum AgentKind: String, CaseIterable, Sendable {
    case claude
    case codex

    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    /// Tools that ask the user a question rather than for permission.
    public static let questionTools: Set<String> = ["AskUserQuestion", "request_user_input"]
}
