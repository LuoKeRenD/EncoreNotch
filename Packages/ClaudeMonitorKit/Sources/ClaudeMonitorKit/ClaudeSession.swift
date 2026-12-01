import Foundation

public enum ClaudeSessionState: Equatable, Sendable {
    case waitingForInput
    case working(tool: String?)
    case waitingForApproval(tool: String?)
    case compacting
    case failed(reason: String?)
}

public struct ClaudeSession: Identifiable, Equatable, Sendable {
    public let id: String
    public var cwd: String?
    public var title: String?
    public let startedAt: Date
    public var transcriptPath: String?
    public var state: ClaudeSessionState
    public var turnStartedAt: Date?
    public var lastActivity: Date
    public var runningSubagents: Int
    /// The last turn ended because the user interrupted it, not because it finished.
    public var lastTurnInterrupted = false
    /// The first line of the latest prompt: what the agent was asked to do.
    public var task: String?
    /// The latest tool call, such as the command it runs or the file it edits.
    public var action: String?
    var stateBeforeCompact: ClaudeSessionState?

    /// The working folder's name, or `fallback` (the agent's name) without one.
    public func projectName(or fallback: String) -> String {
        guard let cwd, !cwd.isEmpty else { return fallback }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }

    public var projectName: String { projectName(or: AgentKind.claude.displayName) }

    /// What tells this session apart from others shown alongside it: its
    /// custom title, or for an untitled session sharing a project name, when
    /// it was first seen and the start of its ID.
    public func identityLabel(among sessions: [ClaudeSession]) -> String? {
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        guard sessions.contains(where: { $0.id != id && $0.projectName == projectName }) else { return nil }
        return "\(startedAt.formatted(date: .omitted, time: .shortened)) · #\(id.prefix(6))"
    }

    init(id: String, timestamp: Date) {
        self.id = id
        self.startedAt = timestamp
        self.state = .waitingForInput
        self.lastActivity = timestamp
        self.runningSubagents = 0
    }
}

/// Folds hook events into session state. Pure, so it can be tested directly.
public enum SessionReducer {
    public static func apply(_ event: HookEvent, to sessions: inout [String: ClaudeSession]) {
        if event.name == "SessionEnd" {
            sessions[event.sessionID] = nil
            return
        }

        var session = sessions[event.sessionID] ?? ClaudeSession(id: event.sessionID, timestamp: event.timestamp)
        session.lastActivity = max(session.lastActivity, event.timestamp)
        session.cwd = event.cwd ?? session.cwd
        session.title = event.sessionTitle ?? session.title
        session.transcriptPath = event.transcriptPath ?? session.transcriptPath

        switch event.name {
        case "UserPromptSubmit":
            session.state = .working(tool: nil)
            session.turnStartedAt = event.timestamp
            session.lastTurnInterrupted = false
            session.task = event.prompt ?? session.task
            session.action = nil
        case "PreInvocation":
            // Antigravity: runs before each model call in a turn.
            session.state = .working(tool: nil)
            session.turnStartedAt = session.turnStartedAt ?? event.timestamp
            session.lastTurnInterrupted = false
            session.task = event.prompt ?? session.task
        case "PreToolUse":
            // A question tool waits for the user much like a permission prompt.
            // Codex and Antigravity ask this way, with no PermissionRequest to follow.
            if let tool = event.toolName, AgentKind.questionTools.contains(tool) {
                session.state = .waitingForApproval(tool: tool)
            } else {
                session.state = .working(tool: event.toolName)
            }
            session.action = event.toolSummary
            session.turnStartedAt = session.turnStartedAt ?? event.timestamp
        case "PermissionRequest":
            session.state = .waitingForApproval(tool: event.toolName)
            session.action = event.toolSummary ?? session.action
        case "PostToolUse", "PostToolUseFailure", "PermissionDenied", "PostInvocation":
            // A background task can report after the turn already ended.
            if session.turnStartedAt != nil {
                session.state = .working(tool: nil)
                session.action = event.toolSummary ?? session.action
            }
        case "Notification":
            applyNotification(event, to: &session)
        case "Stop":
            if event.terminationReason == "USER_CANCELED" {
                endTurn(&session, state: .waitingForInput)
                session.lastTurnInterrupted = true
            } else if event.terminationReason == "ERROR" || event.error != nil {
                endTurn(&session, state: .failed(reason: event.error))
                session.lastTurnInterrupted = true
            } else {
                endTurn(&session, state: .waitingForInput)
                session.lastTurnInterrupted = false
            }
        case "Interrupt":
            // Codex: the user stopped the turn.
            endTurn(&session, state: .waitingForInput)
            session.lastTurnInterrupted = true
        case "StopFailure":
            endTurn(&session, state: .failed(reason: event.error))
        case "SubagentStart":
            session.runningSubagents += 1
        case "SubagentStop":
            session.runningSubagents = max(0, session.runningSubagents - 1)
        case "PreCompact":
            session.stateBeforeCompact = session.state
            session.state = .compacting
        case "PostCompact":
            session.state = session.stateBeforeCompact ?? .waitingForInput
            session.stateBeforeCompact = nil
        default:
            break
        }

        sessions[event.sessionID] = session
    }

    private static func applyNotification(_ event: HookEvent, to session: inout ClaudeSession) {
        switch event.notificationType {
        case "permission_prompt":
            // PermissionRequest normally arrived first and already named the tool.
            if case .waitingForApproval = session.state { return }
            session.state = .waitingForApproval(tool: nil)
        case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
            session.state = .waitingForApproval(tool: nil)
        case "idle_prompt":
            if session.turnStartedAt == nil { session.state = .waitingForInput }
        default:
            break
        }
    }

    private static func endTurn(_ session: inout ClaudeSession, state: ClaudeSessionState) {
        session.state = state
        session.turnStartedAt = nil
        session.runningSubagents = 0
        session.stateBeforeCompact = nil
        // The task stays, so a finished session still shows what it did.
        session.action = nil
    }
}
