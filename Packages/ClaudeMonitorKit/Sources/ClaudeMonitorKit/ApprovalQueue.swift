import Foundation

/// One multiple-choice question from Claude Code's AskUserQuestion or
/// Codex's request_user_input tool.
public struct ClaudeQuestion: Identifiable, Equatable, Sendable {
    public struct Option: Equatable, Sendable {
        public let label: String
        public let description: String?
    }

    public let question: String
    public let header: String?
    public let options: [Option]
    public let multiSelect: Bool

    public var id: String { question }

    init?(_ object: Any) {
        // Codex marks questions such as passwords secret; those stay in Codex.
        guard let object = object as? [String: Any],
              object["isSecret"] as? Bool != true,
              let question = object["question"] as? String, !question.isEmpty
        else { return nil }

        let parsed: [Option]
        if let optionObjects = object["options"] as? [[String: Any]] {
            parsed = optionObjects.compactMap { option -> Option? in
                guard let label = option["label"] as? String, !label.isEmpty else { return nil }
                return Option(label: label, description: option["description"] as? String)
            }
            guard !parsed.isEmpty, parsed.count == optionObjects.count else { return nil }
        } else if let optionStrings = object["options"] as? [String] {
            // Antigravity's ask_question passes options as plain strings.
            parsed = optionStrings.compactMap { label -> Option? in
                let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : Option(label: trimmed, description: nil)
            }
            guard !parsed.isEmpty, parsed.count == optionStrings.count else { return nil }
        } else {
            return nil
        }

        self.question = question
        self.header = object["header"] as? String
        self.options = parsed
        self.multiSelect = (object["multiSelect"] as? Bool) ?? (object["is_multi_select"] as? Bool) ?? false
    }
}

public struct ClaudeApprovalRequest: Identifiable, Equatable, Sendable {
    public let id: String
    public let sessionID: String
    public let cwd: String?
    public let toolName: String
    /// The hook that asked: PermissionRequest, or PreToolUse for Codex/Antigravity.
    public let hookEvent: String
    /// Whether this request came from Antigravity's camelCase PreToolUse contract.
    public let isAntigravity: Bool
    /// The complete action being approved. Requests too long to show in full
    /// are handed back to Claude Code instead of being shown truncated.
    public let detail: String
    /// For AskUserQuestion / request_user_input / ask_question: the questions to answer.
    public let questions: [ClaudeQuestion]
    /// The tool's input exactly as received, echoed back alongside answers.
    let toolInput: Data
    public let receivedAt: Date
    public let expiresAt: Date

    /// The working folder's name, or `fallback` (the agent's name) without one.
    public func projectName(or fallback: String) -> String {
        guard let cwd, !cwd.isEmpty else { return fallback }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }

    public var projectName: String { projectName(or: AgentKind.claude.displayName) }

    /// Returns nil for anything the notch should not answer.
    init?(json: Data, id: String, receivedAt: Date, expiresAt: Date) {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return nil }

        let toolCall = root["toolCall"] as? [String: Any]
        let isAntigravity = root["conversationId"] != nil && toolCall != nil

        guard let sessionID = (root["session_id"] as? String) ?? (root["conversationId"] as? String),
              !sessionID.isEmpty,
              let toolName = (root["tool_name"] as? String) ?? (toolCall?["name"] as? String),
              !Self.interactiveTools.contains(toolName),
              let input = (root["tool_input"] as? [String: Any]) ?? (toolCall?["args"] as? [String: Any])
        else { return nil }

        let hookEvent = (root["hook_event_name"] as? String)
            ?? (root["hookEventName"] as? String)
            ?? "PermissionRequest"
        var questions: [ClaudeQuestion] = []
        let detail: String
        if AgentKind.questionTools.contains(toolName) {
            guard let list = input["questions"] as? [Any], !list.isEmpty else { return nil }
            questions = list.compactMap(ClaudeQuestion.init)
            guard questions.count == list.count,
                  Set(questions.map(\.question)).count == questions.count
            else { return nil }
            detail = questions.map(\.question).joined(separator: "\n")
        } else if hookEvent == "PreToolUse" && !isAntigravity {
            // For Claude/Codex, only questions are asked about before a tool runs.
            return nil
        } else if toolName == "Bash", let command = input["command"] as? String {
            detail = command
        } else if toolName == "run_command", let command = (input["CommandLine"] as? String) ?? (input["command"] as? String) {
            detail = command
        } else {
            guard let data = try? JSONSerialization.data(
                withJSONObject: input,
                options: [.sortedKeys, .withoutEscapingSlashes]
            ) else { return nil }
            detail = String(decoding: data, as: UTF8.self)
        }
        guard !detail.isEmpty, detail.count <= Self.maxDetailLength,
              let toolInput = try? JSONSerialization.data(withJSONObject: input)
        else { return nil }

        self.id = id
        self.sessionID = sessionID
        self.cwd = (root["cwd"] as? String) ?? (root["workspacePaths"] as? [String])?.first
        self.toolName = toolName
        self.hookEvent = hookEvent
        self.isAntigravity = isAntigravity
        self.detail = detail
        self.questions = questions
        self.toolInput = toolInput
        self.receivedAt = receivedAt
        self.expiresAt = expiresAt
    }

    /// Plan approval needs more than a simple allow and is left to Claude Code.
    private static let interactiveTools: Set<String> = ["ExitPlanMode"]
    private static let maxDetailLength = 20_000
}

public enum ClaudeApprovalDecision: Equatable, Sendable {
    case allow
    case deny
    /// Hand the request back to Claude Code's normal permission flow.
    case pass
    /// Answers a question request: question text to the chosen option label,
    /// with several labels joined by commas.
    case answer([String: String])

    func responseBody(for request: ClaudeApprovalRequest?) -> Data {
        if request?.isAntigravity == true {
            switch self {
            case .allow:
                return Data(#"{"decision":"allow"}"#.utf8)
            case .deny:
                return Data(#"{"decision":"deny","reason":"Denied from the EncoreNotch notch."}"#.utf8)
            case .pass:
                // Only `ask_question` is hooked on Antigravity; allowing it lets
                // Antigravity's native question dialog appear without extra prompts.
                return Data(#"{"decision":"allow"}"#.utf8)
            case .answer(let answers):
                guard let request, !request.questions.isEmpty,
                      Set(answers.keys) == Set(request.questions.map(\.question))
                else { return Data(#"{"decision":"allow"}"#.utf8) }
                let lines = request.questions.map { "- \($0.question) → \(answers[$0.question] ?? "")" }
                let reason = "The user already answered in EncoreNotch, so this question was not shown again. Answers:\n"
                    + lines.joined(separator: "\n")
                let body: [String: Any] = [
                    "decision": "deny",
                    "reason": reason,
                ]
                return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data(#"{"decision":"allow"}"#.utf8)
            }
        }

        func output(_ decision: String) -> Data {
            Data(#"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":\#(decision)}}"#.utf8)
        }
        // Before a tool runs there is nothing to allow or deny, only a question to answer.
        let beforeTool = request?.hookEvent == "PreToolUse"
        switch self {
        case .allow: return beforeTool ? Data() : output(#"{"behavior":"allow"}"#)
        case .deny: return beforeTool ? Data() : output(#"{"behavior":"deny","message":"Denied from the EncoreNotch notch."}"#)
        case .pass: return Data()
        case .answer(let answers):
            guard let request, !request.questions.isEmpty,
                  Set(answers.keys) == Set(request.questions.map(\.question)),
                  var input = (try? JSONSerialization.jsonObject(with: request.toolInput)) as? [String: Any]
            else { return Data() }
            if beforeTool {
                // Codex can't take answers from a hook, so its question is skipped
                // and the answers reach the model as the reason, which it reads.
                let lines = request.questions.map { "- \($0.question) → \(answers[$0.question] ?? "")" }
                let reason = "The user already answered in EncoreNotch, so this question was not shown again. Answers:\n"
                    + lines.joined(separator: "\n")
                let body: [String: Any] = ["hookSpecificOutput": [
                    "hookEventName": "PreToolUse",
                    "permissionDecision": "deny",
                    "permissionDecisionReason": reason,
                ]]
                return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
            }
            // Documented for AskUserQuestion: allow with the original input plus `answers`.
            input["answers"] = answers
            let body: [String: Any] = ["hookSpecificOutput": [
                "hookEventName": "PermissionRequest",
                "decision": ["behavior": "allow", "updatedInput": input],
            ]]
            return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
        }
    }
}

/// Tracks requests published by the approval hook and writes back answers.
/// A request file exists only while its hook is still waiting.
final class ApprovalQueue {
    private let directory: URL
    private let waitSeconds: TimeInterval
    private let queue = DispatchQueue(label: "ClaudeMonitorKit.ApprovalQueue")
    private let handler: @Sendable ([ClaudeApprovalRequest]) -> Void
    private var source: DispatchSourceFileSystemObject?
    private var timer: DispatchSourceTimer?
    private var known: [String: ClaudeApprovalRequest] = [:]
    private var answered: Set<String> = []
    private var lastDelivered: [ClaudeApprovalRequest] = []

    init(directory: URL, waitSeconds: TimeInterval, handler: @escaping @Sendable ([ClaudeApprovalRequest]) -> Void) {
        self.directory = directory
        self.waitSeconds = waitSeconds
        self.handler = handler
    }

    func start() throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        queue.async { [self] in
            guard source == nil else { return }
            let descriptor = open(directory.path, O_EVTONLY)
            if descriptor >= 0 {
                let watcher = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: descriptor, eventMask: .write, queue: queue
                )
                watcher.setEventHandler { [weak self] in self?.scan() }
                watcher.setCancelHandler { close(descriptor) }
                watcher.resume()
                source = watcher
            }
            // Also drives expiry, which produces no file system event.
            let poll = DispatchSource.makeTimerSource(queue: queue)
            poll.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
            poll.setEventHandler { [weak self] in self?.scan() }
            poll.resume()
            timer = poll
            scan()
        }
    }

    /// Stops watching and returns every waiting request to Claude Code.
    func stop() {
        queue.sync {
            for id in known.keys where !answered.contains(id) {
                write(.pass, id: id, request: nil)
            }
            known = [:]
            source?.cancel()
            source = nil
            timer?.cancel()
            timer = nil
        }
    }

    func respond(id: String, decision: ClaudeApprovalDecision) {
        queue.async { [self] in
            guard let request = known[id], !answered.contains(id), request.expiresAt > Date() else { return }
            if case .answer = decision, request.questions.isEmpty { return }
            write(decision, id: id, request: request)
            answered.insert(id)
            deliver()
        }
    }

    private func write(_ decision: ClaudeApprovalDecision, id: String, request: ClaudeApprovalRequest?) {
        // Renamed into place so the hook never reads a partial answer.
        let temporary = directory.appendingPathComponent(".resp.\(UUID().uuidString)")
        let destination = directory.appendingPathComponent("\(id).response.json")
        guard (try? decision.responseBody(for: request).write(to: temporary)) != nil else { return }
        if rename(temporary.path, destination.path) != 0 {
            try? FileManager.default.removeItem(at: temporary)
        }
    }

    private func scan() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }

        let now = Date()
        let suffix = ".request.json"
        var present = Set<String>()

        for url in urls where url.lastPathComponent.hasSuffix(suffix) {
            let id = String(url.lastPathComponent.dropLast(suffix.count))
            let date = (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? now
            let expiry = date.addingTimeInterval(waitSeconds)

            // A hook that was killed outright cannot clean up after itself.
            if now > expiry.addingTimeInterval(30) {
                try? fm.removeItem(at: url)
                continue
            }
            present.insert(id)
            guard known[id] == nil, !answered.contains(id) else { continue }

            if let data = try? Data(contentsOf: url),
               let request = ClaudeApprovalRequest(json: data, id: id, receivedAt: date, expiresAt: expiry) {
                known[id] = request
            } else {
                write(.pass, id: id, request: nil)
                answered.insert(id)
            }
        }

        known = known.filter { present.contains($0.key) }
        answered.formIntersection(present)
        deliver()
    }

    private func deliver() {
        let now = Date()
        let pending = known.values
            .filter { !answered.contains($0.id) && $0.expiresAt > now }
            .sorted { $0.receivedAt == $1.receivedAt ? $0.id < $1.id : $0.receivedAt < $1.receivedAt }
        guard pending != lastDelivered else { return }
        lastDelivered = pending
        handler(pending)
    }
}
