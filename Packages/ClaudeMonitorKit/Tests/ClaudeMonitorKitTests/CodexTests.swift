import XCTest
@testable import ClaudeMonitorKit

/// Codex uses the same hook shapes as Claude Code; these cover where it differs.
final class CodexTests: XCTestCase {
    private var root: URL!
    private var paths: ClaudeMonitorPaths!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("codex monitor \(UUID().uuidString)")
        let config = root.appendingPathComponent("codex")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        paths = ClaudeMonitorPaths(agent: .codex, configDirectory: config, supportDirectory: root.appendingPathComponent("support"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func hooks() throws -> [String: Any] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: paths.settingsFile)) as? [String: Any])
        return try XCTUnwrap(root["hooks"] as? [String: Any])
    }

    func testPathsAreSeparateFromClaudeCode() {
        let claude = ClaudeMonitorPaths(claudeConfigDirectory: root, supportDirectory: root.appendingPathComponent("support"))
        XCTAssertEqual(paths.settingsFile.lastPathComponent, "hooks.json")
        XCTAssertNotEqual(paths.hookScript, claude.hookScript)
        XCTAssertNotEqual(paths.approvalScript, claude.approvalScript)
        XCTAssertNotEqual(paths.spoolDirectory, claude.spoolDirectory)
        XCTAssertNotEqual(paths.approvalDirectory, claude.approvalDirectory)
        XCTAssertNotEqual(paths.pidFile, claude.pidFile)
    }

    func testStandardPathsHonourCodexHome() {
        let custom = ClaudeMonitorPaths.standard(appSupportName: "Test", agent: .codex, environment: ["CODEX_HOME": "/tmp/codex-home"])
        XCTAssertEqual(custom.settingsFile.path, "/tmp/codex-home/hooks.json")
        let fallback = ClaudeMonitorPaths.standard(appSupportName: "Test", agent: .codex, environment: [:])
        XCTAssertTrue(fallback.settingsFile.path.hasSuffix("/.codex/hooks.json"))
    }

    func testInstallWritesCodexEventsAndRemovesThemAgain() throws {
        try Data(#"{"description":"mine","hooks":{"Stop":[{"hooks":[{"type":"command","command":"keep-me"}]}]}}"#.utf8)
            .write(to: paths.settingsFile)
        let installer = ClaudeHookInstaller(paths: paths)
        try installer.install(approvals: true)

        let installed = try hooks()
        XCTAssertEqual(Set(installed.keys), Set(ClaudeHookInstaller.codexEvents))
        XCTAssertNil(installed["Notification"])
        let interrupt = try XCTUnwrap(installed["Interrupt"] as? [[String: Any]])
        let handler = try XCTUnwrap((interrupt.first?["hooks"] as? [[String: Any]])?.first)
        XCTAssertEqual(handler["command"] as? String, installer.hookCommand)
        // Codex allows at most three seconds for Interrupt and SessionEnd.
        XCTAssertEqual(handler["timeout"] as? Int, 3)
        let permission = try XCTUnwrap(installed["PermissionRequest"] as? [[String: Any]])
        XCTAssertEqual(permission.count, 2)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: paths.hookScript.path))

        try installer.uninstall()
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: paths.settingsFile)) as? [String: Any])
        XCTAssertEqual(root["description"] as? String, "mine")
        XCTAssertEqual(try hooks().keys.sorted(), ["Stop"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.hookScript.path))
    }

    func testInterruptEndsTheTurnWithoutCountingAsFinished() {
        var sessions: [String: ClaudeSession] = [:]
        let t0 = Date(timeIntervalSince1970: 1000)
        func send(_ name: String, tool: String? = nil, at offset: TimeInterval) {
            SessionReducer.apply(HookEvent(sessionID: "s", name: name, toolName: tool, timestamp: t0.addingTimeInterval(offset)), to: &sessions)
        }
        send("UserPromptSubmit", at: 0)
        send("PreToolUse", tool: "Bash", at: 1)
        send("Interrupt", at: 2)
        XCTAssertEqual(sessions["s"]?.state, .waitingForInput)
        XCTAssertEqual(sessions["s"]?.lastTurnInterrupted, true)
        XCTAssertNil(sessions["s"]?.turnStartedAt)

        send("UserPromptSubmit", at: 3)
        XCTAssertEqual(sessions["s"]?.lastTurnInterrupted, false)
        send("Stop", at: 4)
        XCTAssertEqual(sessions["s"]?.lastTurnInterrupted, false)
    }

    func testQuestionToolWaitsForTheUser() {
        var sessions: [String: ClaudeSession] = [:]
        let t0 = Date(timeIntervalSince1970: 1000)
        for (offset, (name, tool)) in [("UserPromptSubmit", nil), ("PreToolUse", "request_user_input")].enumerated() {
            SessionReducer.apply(HookEvent(sessionID: "s", name: name, toolName: tool, timestamp: t0.addingTimeInterval(Double(offset))), to: &sessions)
        }
        XCTAssertEqual(sessions["s"]?.state, .waitingForApproval(tool: "request_user_input"))
        SessionReducer.apply(HookEvent(sessionID: "s", name: "PostToolUse", toolName: "request_user_input", timestamp: t0.addingTimeInterval(3)), to: &sessions)
        XCTAssertEqual(sessions["s"]?.state, .working(tool: nil))
    }

    func testQuestionHookWaitsBeforeTheQuestionToolOnlyWhileApprovalsAreOn() throws {
        let installer = ClaudeHookInstaller(paths: paths)
        try installer.install(approvals: true)
        let groups = try XCTUnwrap(try hooks()["PreToolUse"] as? [[String: Any]])
        let question = try XCTUnwrap(groups.first { $0["matcher"] as? String == "^request_user_input$" })
        let handler = try XCTUnwrap((question["hooks"] as? [[String: Any]])?.first)
        XCTAssertEqual(handler["command"] as? String, installer.approvalCommand)

        try installer.install(approvals: false)
        let after = try XCTUnwrap(try hooks()["PreToolUse"] as? [[String: Any]])
        XCTAssertFalse(after.contains { $0["matcher"] as? String == "^request_user_input$" })
        XCTAssertEqual(after.count, 1)
    }

    private let question = #"{"session_id":"thr_1","turn_id":"t1","cwd":"/tmp/app","hook_event_name":"PreToolUse","tool_name":"request_user_input","tool_input":{"isBlocking":true,"questions":[{"id":"q1","header":"Tests","question":"Update the snapshots too?","isOther":true,"isSecret":false,"options":[{"label":"Yes","description":"Rewrite them"},{"label":"No","description":"Leave them"}]}]}}"#

    private func request(_ json: String) -> ClaudeApprovalRequest? {
        ClaudeApprovalRequest(json: Data(json.utf8), id: "r", receivedAt: Date(), expiresAt: Date().addingTimeInterval(60))
    }

    func testAnsweringCodexSkipsItsQuestionAndPassesTheAnswer() throws {
        let request = try XCTUnwrap(request(question))
        XCTAssertEqual(request.hookEvent, "PreToolUse")
        XCTAssertEqual(request.questions.first?.header, "Tests")
        XCTAssertEqual(request.questions.first?.options.map(\.label), ["Yes", "No"])

        let body = ClaudeApprovalDecision.answer(["Update the snapshots too?": "Yes"]).responseBody(for: request)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let output = try XCTUnwrap(root["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(output["hookEventName"] as? String, "PreToolUse")
        XCTAssertEqual(output["permissionDecision"] as? String, "deny")
        let reason = try XCTUnwrap(output["permissionDecisionReason"] as? String)
        XCTAssertTrue(reason.contains("Update the snapshots too? → Yes"))

        // Allow and deny mean nothing before a tool runs, so they hand the question back.
        XCTAssertTrue(ClaudeApprovalDecision.allow.responseBody(for: request).isEmpty)
        XCTAssertTrue(ClaudeApprovalDecision.deny.responseBody(for: request).isEmpty)
    }

    func testSecretAndFreeTextQuestionsStayInCodex() {
        XCTAssertNil(request(question.replacingOccurrences(of: #""isSecret":false"#, with: #""isSecret":true"#)))
        let freeText = #"{"session_id":"thr_1","hook_event_name":"PreToolUse","tool_name":"request_user_input","tool_input":{"questions":[{"id":"q1","header":"Name","question":"What should it be called?"}]}}"#
        XCTAssertNil(request(freeText))
        let otherTool = #"{"session_id":"thr_1","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}"#
        XCTAssertNil(request(otherTool))
    }

    /// Codex reads the same PermissionRequest decision shape.
    func testApprovalHookAnswersCodex() throws {
        let installer = ClaudeHookInstaller(paths: paths, approvalWaitSeconds: 20)
        try installer.install(approvals: true)
        try Data(String(ProcessInfo.processInfo.processIdentifier).utf8).write(to: paths.pidFile)

        let shown = expectation(description: "request shown")
        shown.assertForOverFulfill = false
        let box = RequestBox()
        let queue = ApprovalQueue(directory: paths.approvalDirectory, waitSeconds: 20) { pending in
            if let first = pending.first {
                box.request = first
                shown.fulfill()
            }
        }
        try queue.start()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", installer.approvalCommand]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        let payload = #"{"session_id":"thr_1","turn_id":"t1","cwd":"/tmp/app","hook_event_name":"PermissionRequest","model":"gpt","permission_mode":"default","tool_name":"Bash","tool_input":{"command":"npm test","description":"Run the tests"}}"#
        input.fileHandleForWriting.write(Data(payload.utf8))
        try input.fileHandleForWriting.close()

        wait(for: [shown], timeout: 8)
        let request = try XCTUnwrap(box.request)
        XCTAssertEqual(request.detail, "npm test")
        queue.respond(id: request.id, decision: .allow)
        process.waitUntilExit()
        queue.stop()

        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: output.fileHandleForReading.readDataToEndOfFile()) as? [String: Any])
        let specific = try XCTUnwrap(body["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(specific["hookEventName"] as? String, "PermissionRequest")
        XCTAssertEqual((specific["decision"] as? [String: Any])?["behavior"] as? String, "allow")
    }
}

private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ClaudeApprovalRequest?
    var request: ClaudeApprovalRequest? {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}
