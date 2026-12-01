import XCTest
@testable import ClaudeMonitorKit

final class AntigravityTests: XCTestCase {
    private var root: URL!
    private var paths: ClaudeMonitorPaths!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("antigravity monitor \(UUID().uuidString)")
        let config = root.appendingPathComponent("gemini-config")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        paths = ClaudeMonitorPaths(agent: .antigravity, configDirectory: config, supportDirectory: root.appendingPathComponent("support"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testStandardPathsPointToGeminiConfigHooks() {
        let standard = ClaudeMonitorPaths.standard(appSupportName: "Test", agent: .antigravity, environment: [:])
        XCTAssertTrue(standard.settingsFile.path.hasSuffix("/.gemini/config/hooks.json"))
        XCTAssertEqual(standard.hookScript.lastPathComponent, "antigravity-hook.sh")
        XCTAssertEqual(standard.pidFile.lastPathComponent, "antigravity-monitor.pid")
    }

    func testInstallWritesNamedEntryPreservingOtherHooksAndRemovesCleanly() throws {
        try Data(#"{"lint-checker":{"PostToolUse":[{"matcher":"run_command","hooks":[{"type":"command","command":"./lint.sh"}]}]}}"#.utf8)
            .write(to: paths.settingsFile)
        let installer = ClaudeHookInstaller(paths: paths)
        try installer.install()

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: paths.settingsFile)) as? [String: Any])
        XCTAssertNotNil(json["lint-checker"])
        let entry = try XCTUnwrap(json["encore-notch"] as? [String: Any])

        // Flat events: direct handler array
        let preInv = try XCTUnwrap(entry["PreInvocation"] as? [[String: Any]])
        XCTAssertEqual(preInv.first?["command"] as? String, installer.hookCommand)
        let stop = try XCTUnwrap(entry["Stop"] as? [[String: Any]])
        XCTAssertEqual(stop.first?["command"] as? String, installer.hookCommand)

        // Grouped events: only PostToolUse (never PreToolUse, which requires a permission decision)
        XCTAssertNil(entry["PreToolUse"])
        let postTool = try XCTUnwrap(entry["PostToolUse"] as? [[String: Any]])
        XCTAssertEqual(postTool.first?["matcher"] as? String, "*")
        let postToolHooks = try XCTUnwrap(postTool.first?["hooks"] as? [[String: Any]])
        XCTAssertEqual(postToolHooks.first?["command"] as? String, installer.hookCommand)

        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: paths.hookScript.path))
        let script = try String(contentsOf: paths.hookScript, encoding: .utf8)
        XCTAssertTrue(script.contains("printf '{}'"))

        try installer.uninstall()
        let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: paths.settingsFile)) as? [String: Any])
        XCTAssertNotNil(after["lint-checker"])
        XCTAssertNil(after["encore-notch"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.hookScript.path))
    }

    func testCamelCasePayloadAndSessionLifecycle() throws {
        let t0 = Date(timeIntervalSince1970: 2000)
        var sessions: [String: ClaudeSession] = [:]

        let preInvJSON = Data(#"""
        {
          "conversationId": "conv-123",
          "workspacePaths": ["/Users/test/EncoreNotch"],
          "transcriptPath": "/tmp/transcript.jsonl",
          "lastUserInput": "Add Antigravity monitoring\nWith nice animation",
          "hookEventName": "PreInvocation",
          "cwd": "/Users/test/EncoreNotch"
        }
        """#.utf8)
        let preInv = try XCTUnwrap(HookEvent(json: preInvJSON, timestamp: t0))
        SessionReducer.apply(preInv, to: &sessions)
        XCTAssertEqual(sessions["conv-123"]?.state, .working(tool: nil))
        XCTAssertEqual(sessions["conv-123"]?.task, "Add Antigravity monitoring")
        XCTAssertEqual(sessions["conv-123"]?.projectName(or: "Antigravity"), "EncoreNotch")

        let preToolJSON = Data(#"""
        {
          "conversationId": "conv-123",
          "hookEventName": "PreToolUse",
          "toolCall": {
            "id": "call_1",
            "name": "run_command",
            "args": { "CommandLine": "swift test" }
          }
        }
        """#.utf8)
        let preTool = try XCTUnwrap(HookEvent(json: preToolJSON, timestamp: t0.addingTimeInterval(1)))
        SessionReducer.apply(preTool, to: &sessions)
        XCTAssertEqual(sessions["conv-123"]?.state, .working(tool: "run_command"))
        XCTAssertEqual(sessions["conv-123"]?.action, "swift test")

        // Normal Stop marks turn complete (not interrupted)
        let stopNormalJSON = Data(#"""
        {
          "conversationId": "conv-123",
          "hookEventName": "Stop",
          "terminationReason": "NO_TOOL_CALL",
          "error": ""
        }
        """#.utf8)
        let stopNormal = try XCTUnwrap(HookEvent(json: stopNormalJSON, timestamp: t0.addingTimeInterval(2)))
        SessionReducer.apply(stopNormal, to: &sessions)
        XCTAssertEqual(sessions["conv-123"]?.state, .waitingForInput)
        XCTAssertEqual(sessions["conv-123"]?.lastTurnInterrupted, false)

        // USER_CANCELED Stop marks turn interrupted so no celebration plays
        SessionReducer.apply(preInv, to: &sessions)
        let stopCancelJSON = Data(#"""
        {
          "conversationId": "conv-123",
          "hookEventName": "Stop",
          "terminationReason": "USER_CANCELED",
          "error": ""
        }
        """#.utf8)
        let stopCancel = try XCTUnwrap(HookEvent(json: stopCancelJSON, timestamp: t0.addingTimeInterval(3)))
        SessionReducer.apply(stopCancel, to: &sessions)
        XCTAssertEqual(sessions["conv-123"]?.state, .waitingForInput)
        XCTAssertEqual(sessions["conv-123"]?.lastTurnInterrupted, true)
    }

    func testApprovalsInstallPreToolUseMatcherAndFormatResponses() throws {
        let installer = ClaudeHookInstaller(paths: paths)
        try installer.install(approvals: true)

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: paths.settingsFile)) as? [String: Any])
        let entry = try XCTUnwrap(json["encore-notch"] as? [String: Any])
        let preTool = try XCTUnwrap(entry["PreToolUse"] as? [[String: Any]])
        XCTAssertEqual(preTool.first?["matcher"] as? String, "^ask_question$")
        let preToolHooks = try XCTUnwrap(preTool.first?["hooks"] as? [[String: Any]])
        XCTAssertEqual(preToolHooks.first?["command"] as? String, installer.approvalCommand)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: paths.approvalScript.path))

        let script = try String(contentsOf: paths.approvalScript, encoding: .utf8)
        XCTAssertTrue(script.contains(#"{"decision":"allow"}"#))

        // Turning approvals off removes PreToolUse and deletes approval script
        try installer.install(approvals: false)
        let afterOff = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: paths.settingsFile)) as? [String: Any])
        let entryOff = try XCTUnwrap(afterOff["encore-notch"] as? [String: Any])
        XCTAssertNil(entryOff["PreToolUse"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.approvalScript.path))

        // Command approval parsing & responses
        let cmdPayload = Data(#"""
        {
          "conversationId": "conv-9",
          "cwd": "/Users/test/EncoreNotch",
          "hookEventName": "PreToolUse",
          "toolCall": {
            "id": "call_1",
            "name": "run_command",
            "args": { "CommandLine": "git status" }
          }
        }
        """#.utf8)
        let now = Date()
        let cmdReq = try XCTUnwrap(ClaudeApprovalRequest(json: cmdPayload, id: "r1", receivedAt: now, expiresAt: now.addingTimeInterval(60)))
        XCTAssertTrue(cmdReq.isAntigravity)
        XCTAssertEqual(cmdReq.detail, "git status")
        XCTAssertEqual(String(decoding: ClaudeApprovalDecision.allow.responseBody(for: cmdReq), as: UTF8.self), #"{"decision":"allow"}"#)
        XCTAssertEqual(String(decoding: ClaudeApprovalDecision.pass.responseBody(for: cmdReq), as: UTF8.self), #"{"decision":"allow"}"#)

        // ask_question with string options & is_multi_select
        let qPayload = Data(#"""
        {
          "conversationId": "conv-9",
          "cwd": "/Users/test/EncoreNotch",
          "hookEventName": "PreToolUse",
          "toolCall": {
            "id": "call_2",
            "name": "ask_question",
            "args": {
              "questions": [
                {
                  "question": "Pick features",
                  "is_multi_select": true,
                  "options": ["Option A", "Option B"]
                }
              ]
            }
          }
        }
        """#.utf8)
        let qReq = try XCTUnwrap(ClaudeApprovalRequest(json: qPayload, id: "r2", receivedAt: now, expiresAt: now.addingTimeInterval(60)))
        XCTAssertEqual(qReq.questions.count, 1)
        XCTAssertTrue(qReq.questions[0].multiSelect)
        XCTAssertEqual(qReq.questions[0].options.map(\.label), ["Option A", "Option B"])

        let answerBody = ClaudeApprovalDecision.answer(["Pick features": "Option A"]).responseBody(for: qReq)
        let answerJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: answerBody) as? [String: Any])
        XCTAssertEqual(answerJSON["decision"] as? String, "deny")
        XCTAssertTrue((answerJSON["reason"] as? String)?.contains("Option A") == true)
    }
}
