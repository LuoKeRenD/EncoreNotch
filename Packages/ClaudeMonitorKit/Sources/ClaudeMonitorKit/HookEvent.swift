import Foundation

/// A coding agent's lifecycle event. Only the fields the monitor displays are
/// kept: a one-line summary of a prompt or tool call, never tool output.
public struct HookEvent: Equatable, Sendable {
    public var sessionID: String
    public var name: String
    public var cwd: String?
    public var transcriptPath: String?
    public var toolName: String?
    public var notificationType: String?
    public var terminationReason: String?
    public var error: String?
    public var sessionTitle: String?
    /// The first line of the prompt, shortened, on UserPromptSubmit or PreInvocation.
    public var prompt: String?
    /// A short description of the tool call, such as the command or file.
    public var toolSummary: String?
    public var timestamp: Date

    public init(
        sessionID: String,
        name: String,
        cwd: String? = nil,
        transcriptPath: String? = nil,
        toolName: String? = nil,
        notificationType: String? = nil,
        terminationReason: String? = nil,
        error: String? = nil,
        sessionTitle: String? = nil,
        prompt: String? = nil,
        toolSummary: String? = nil,
        timestamp: Date
    ) {
        self.sessionID = sessionID
        self.name = name
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.toolName = toolName
        self.notificationType = notificationType
        self.terminationReason = terminationReason
        self.error = error
        self.sessionTitle = sessionTitle
        self.prompt = prompt
        self.toolSummary = toolSummary
        self.timestamp = timestamp
    }

    private struct Payload: Decodable {
        let session_id: String?
        let conversationId: String?
        let hook_event_name: String?
        let hookEventName: String?
        let cwd: String?
        let workspacePaths: [String]?
        let transcript_path: String?
        let transcriptPath: String?
        let tool_name: String?
        let notification_type: String?
        let terminationReason: String?
        let error: String?
        let session_title: String?
    }

    /// Returns nil for malformed or truncated payloads.
    public init?(json: Data, timestamp: Date) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: json),
              let sessionID = payload.session_id ?? payload.conversationId, !sessionID.isEmpty,
              let eventName = payload.hook_event_name ?? payload.hookEventName, !eventName.isEmpty
        else { return nil }
        let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
        let toolCall = root?["toolCall"] as? [String: Any]
        let resolvedToolName = payload.tool_name ?? (toolCall?["name"] as? String)
        let resolvedToolInput = root?["tool_input"] ?? toolCall?["args"]
        let resolvedPrompt = (root?["prompt"] as? String) ?? (root?["lastUserInput"] as? String)
        let resolvedCwd = payload.cwd ?? payload.workspacePaths?.first
        let resolvedError = payload.error.flatMap { $0.isEmpty ? nil : $0 }

        self.init(
            sessionID: sessionID,
            name: eventName,
            cwd: resolvedCwd,
            transcriptPath: payload.transcript_path ?? payload.transcriptPath,
            toolName: resolvedToolName,
            notificationType: payload.notification_type,
            terminationReason: payload.terminationReason,
            error: resolvedError,
            sessionTitle: payload.session_title,
            prompt: ActivitySummary.line(resolvedPrompt),
            toolSummary: ActivitySummary.tool(resolvedToolName, input: resolvedToolInput),
            timestamp: timestamp
        )
    }
}
