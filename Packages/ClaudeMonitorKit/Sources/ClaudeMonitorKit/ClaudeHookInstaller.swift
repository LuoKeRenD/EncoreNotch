import Foundation

public struct ClaudeMonitorPaths: Equatable, Sendable {
    public let agent: AgentKind
    /// Where the agent reads hooks: Claude Code's settings.json or Codex's hooks.json.
    public let settingsFile: URL
    public let hookScript: URL
    public let spoolDirectory: URL
    public let pidFile: URL
    public let backupDirectory: URL
    public let approvalScript: URL
    public let approvalDirectory: URL

    public init(claudeConfigDirectory: URL, supportDirectory: URL) {
        self.init(agent: .claude, configDirectory: claudeConfigDirectory, supportDirectory: supportDirectory)
    }

    /// Each agent gets its own scripts, folders and pid file, so the two
    /// monitors start and stop independently.
    public init(agent: AgentKind, configDirectory: URL, supportDirectory: URL) {
        self.agent = agent
        switch agent {
        case .claude:
            settingsFile = configDirectory.appendingPathComponent("settings.json")
            hookScript = supportDirectory.appendingPathComponent("claude-hook.sh")
            approvalScript = supportDirectory.appendingPathComponent("claude-approval-hook.sh")
            approvalDirectory = supportDirectory.appendingPathComponent("claude-approvals", isDirectory: true)
            spoolDirectory = supportDirectory.appendingPathComponent("claude-events", isDirectory: true)
            pidFile = supportDirectory.appendingPathComponent("monitor.pid")
            backupDirectory = supportDirectory.appendingPathComponent("settings-backups", isDirectory: true)
        case .codex:
            settingsFile = configDirectory.appendingPathComponent("hooks.json")
            hookScript = supportDirectory.appendingPathComponent("codex-hook.sh")
            approvalScript = supportDirectory.appendingPathComponent("codex-approval-hook.sh")
            approvalDirectory = supportDirectory.appendingPathComponent("codex-approvals", isDirectory: true)
            spoolDirectory = supportDirectory.appendingPathComponent("codex-events", isDirectory: true)
            pidFile = supportDirectory.appendingPathComponent("codex-monitor.pid")
            backupDirectory = supportDirectory.appendingPathComponent("codex-hooks-backups", isDirectory: true)
        case .antigravity:
            settingsFile = configDirectory.appendingPathComponent("hooks.json")
            hookScript = supportDirectory.appendingPathComponent("antigravity-hook.sh")
            approvalScript = supportDirectory.appendingPathComponent("antigravity-approval-hook.sh")
            approvalDirectory = supportDirectory.appendingPathComponent("antigravity-approvals", isDirectory: true)
            spoolDirectory = supportDirectory.appendingPathComponent("antigravity-events", isDirectory: true)
            pidFile = supportDirectory.appendingPathComponent("antigravity-monitor.pid")
            backupDirectory = supportDirectory.appendingPathComponent("antigravity-hooks-backups", isDirectory: true)
        }
    }

    public static func standard(
        appSupportName: String,
        agent: AgentKind = .claude,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> ClaudeMonitorPaths {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appendingPathComponent("Library/Application Support/\(appSupportName)", isDirectory: true)
        let config: URL
        switch agent {
        case .claude:
            config = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? home.appendingPathComponent(".claude", isDirectory: true)
        case .codex:
            config = environment["CODEX_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? home.appendingPathComponent(".codex", isDirectory: true)
        case .antigravity:
            config = home.appendingPathComponent(".gemini/config", isDirectory: true)
        }
        return ClaudeMonitorPaths(agent: agent, configDirectory: config, supportDirectory: support)
    }
}

public enum ClaudeHookInstallerError: LocalizedError, Equatable {
    case malformedSettings(String)

    public var errorDescription: String? {
        switch self {
        case .malformedSettings(let detail):
            return "The hook settings were left unchanged because they could not be read: \(detail)"
        }
    }
}

/// Adds and removes this app's hook entries in Claude Code's settings or Codex's hooks.json.
/// Other settings and other hooks are preserved, and the original file is
/// backed up before any change. Malformed settings are never rewritten.
public struct ClaudeHookInstaller: Sendable {
    public static let events = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse",
        "PostToolUseFailure", "PermissionDenied", "Notification", "Stop", "StopFailure",
        "SubagentStart", "SubagentStop", "PreCompact", "PostCompact", "SessionEnd",
    ]

    /// From Codex's hooks documentation. Codex has no Notification or failure
    /// events, and adds Interrupt for a turn the user stops.
    public static let codexEvents = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse",
        "Stop", "SubagentStart", "SubagentStop", "PreCompact", "PostCompact", "SessionEnd",
        "Interrupt",
    ]

    var events: [String] { paths.agent == .codex ? Self.codexEvents : Self.events }

    static let codexQuestionMatcher = "^request_user_input$"

    /// Codex caps SessionEnd and Interrupt hooks at three seconds.
    var hookTimeout: Int { paths.agent == .codex ? 3 : 5 }

    /// Payloads above this size are cut off and then dropped as invalid JSON.
    static let maxPayloadBytes = 1_048_576

    public let paths: ClaudeMonitorPaths

    /// How long the approval hook waits for an answer from the notch before
    /// handing the request back to Claude Code's normal permission flow.
    public let approvalWaitSeconds: Int

    public init(paths: ClaudeMonitorPaths, approvalWaitSeconds: Int = 90) {
        self.paths = paths
        self.approvalWaitSeconds = approvalWaitSeconds
    }

    /// The exact command strings, used to recognise this app's entries.
    public var hookCommand: String { Self.shellQuoted(paths.hookScript.path) }
    public var approvalCommand: String { Self.shellQuoted(paths.approvalScript.path) }

    static let antigravityHookName = "encore-notch"
    static let antigravityFlatEvents = ["SessionStart", "PreInvocation", "PostInvocation", "Stop"]
    /// Antigravity has no PermissionRequest hook (PreToolUse fires before its
    /// own Auto-approval / Always Allow checks), so observation hooks only
    /// attach to PostToolUse and interactive hooks only match `ask_question`.
    static let antigravityGroupedEvents = ["PostToolUse"]
    static let antigravityQuestionMatcher = "^ask_question$"

    /// The approval hook is only present in settings while `approvals` is true.
    public func install(approvals: Bool = false) throws {
        if paths.agent == .antigravity {
            try installAntigravity(approvals: approvals)
            return
        }
        try writeScript(hookScript, to: paths.hookScript)
        if approvals {
            try writeScript(approvalScript, to: paths.approvalScript)
        }
        var root = try readSettings()
        var hooks = try hooksObject(in: root)

        for event in events {
            guard var groups = hooks[event] as? [[String: Any]] ?? (hooks[event] == nil ? [] : nil) else {
                throw ClaudeHookInstallerError.malformedSettings("hooks.\(event) is not a list")
            }
            if !groups.contains(where: { containsHandler($0, command: hookCommand) }) {
                groups.append(["hooks": [["type": "command", "command": hookCommand, "timeout": hookTimeout] as [String: Any]]])
            }
            hooks[event] = groups
        }

        // Validated as a list by the loop above.
        var permissionGroups = hooks["PermissionRequest"] as? [[String: Any]] ?? []
        if approvals {
            if !permissionGroups.contains(where: { containsHandler($0, command: approvalCommand) }) {
                permissionGroups.append(["hooks": [[
                    "type": "command",
                    "command": approvalCommand,
                    // Longer than the script's own wait, so the script always decides.
                    "timeout": approvalWaitSeconds + 10,
                ] as [String: Any]]])
            }
        } else {
            permissionGroups = permissionGroups.compactMap { removingHandler($0, command: approvalCommand) }
        }
        hooks["PermissionRequest"] = permissionGroups

        // Codex asks questions through a tool and has no PermissionRequest for
        // them, so the approval hook also waits before that tool runs.
        if var questionGroups = hooks["PreToolUse"] as? [[String: Any]] {
            if approvals && paths.agent == .codex {
                if !questionGroups.contains(where: { containsHandler($0, command: approvalCommand) }) {
                    questionGroups.append([
                        "matcher": Self.codexQuestionMatcher,
                        "hooks": [[
                            "type": "command",
                            "command": approvalCommand,
                            "timeout": approvalWaitSeconds + 10,
                        ] as [String: Any]],
                    ])
                }
            } else {
                questionGroups = questionGroups.compactMap { removingHandler($0, command: approvalCommand) }
            }
            hooks["PreToolUse"] = questionGroups
        }

        root["hooks"] = hooks
        try writeSettings(root)

        if !approvals {
            let fm = FileManager.default
            try? fm.removeItem(at: paths.approvalScript)
            try? fm.removeItem(at: paths.approvalDirectory)
        }
    }

    public func uninstall() throws {
        if paths.agent == .antigravity {
            try uninstallAntigravity()
            return
        }
        var root = try readSettings()
        var hooks = try hooksObject(in: root)

        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let remaining = groups
                .compactMap { removingHandler($0, command: hookCommand) }
                .compactMap { removingHandler($0, command: approvalCommand) }
            hooks[event] = remaining.isEmpty ? nil : remaining
        }

        root["hooks"] = hooks.isEmpty ? nil : hooks
        try writeSettings(root)

        let fm = FileManager.default
        try? fm.removeItem(at: paths.hookScript)
        try? fm.removeItem(at: paths.approvalScript)
        try? fm.removeItem(at: paths.spoolDirectory)
        try? fm.removeItem(at: paths.approvalDirectory)
    }

    // MARK: - Antigravity hooks.json

    /// Antigravity's hooks.json maps top-level named hooks to event lists:
    /// flat handler lists for SessionStart/PreInvocation/PostInvocation/Stop,
    /// and matcher-grouped lists for PreToolUse/PostToolUse.
    private func installAntigravity(approvals: Bool) throws {
        try writeScript(antigravityHookScript, to: paths.hookScript)
        if approvals {
            try writeScript(antigravityApprovalScript, to: paths.approvalScript)
        }
        var root = try readSettings()

        let handler: [String: Any] = [
            "type": "command",
            "command": hookCommand,
            "timeout": hookTimeout,
        ]
        var entry: [String: Any] = [:]
        for event in Self.antigravityFlatEvents {
            entry[event] = [handler]
        }
        for event in Self.antigravityGroupedEvents {
            entry[event] = [["matcher": "*", "hooks": [handler]] as [String: Any]]
        }
        if approvals {
            entry["PreToolUse"] = [[
                "matcher": Self.antigravityQuestionMatcher,
                "hooks": [[
                    "type": "command",
                    "command": approvalCommand,
                    "timeout": approvalWaitSeconds + 10,
                ] as [String: Any]],
            ] as [String: Any]]
        }

        root[Self.antigravityHookName] = entry
        try writeSettings(root)

        if !approvals {
            let fm = FileManager.default
            try? fm.removeItem(at: paths.approvalScript)
            try? fm.removeItem(at: paths.approvalDirectory)
        }
    }

    private func uninstallAntigravity() throws {
        var root = try readSettings()
        root.removeValue(forKey: Self.antigravityHookName)
        try writeSettings(root)

        let fm = FileManager.default
        try? fm.removeItem(at: paths.hookScript)
        try? fm.removeItem(at: paths.approvalScript)
        try? fm.removeItem(at: paths.spoolDirectory)
        try? fm.removeItem(at: paths.approvalDirectory)
    }

    /// Publishes an Antigravity `ask_question` PreToolUse request and waits
    /// for the notch's answer. Falls back to `{"decision":"allow"}` on timeout,
    /// stop, or pass so Antigravity's native question dialog runs untouched.
    var antigravityApprovalScript: String {
        """
        #!/bin/sh
        # EncoreNotch Antigravity notch questions. Falls back to {"decision":"allow"}.
        dir=\(Self.shellQuoted(paths.approvalDirectory.path))
        pidfile=\(Self.shellQuoted(paths.pidFile.path))
        pid=$(cat "$pidfile" 2>/dev/null)
        if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
          cat >/dev/null
          printf '{"decision":"allow"}'
          exit 0
        fi
        umask 077
        mkdir -p "$dir" 2>/dev/null
        tmp=$(mktemp "$dir/.tmp.XXXXXX" 2>/dev/null) || { cat >/dev/null; printf '{"decision":"allow"}'; exit 0; }
        head -c \(Self.maxPayloadBytes) >"$tmp"
        cat >/dev/null
        id="$$-${tmp##*/.tmp.}"
        request="$dir/$id.request.json"
        response="$dir/$id.response.json"
        trap 'rm -f "$tmp" "$request" "$response"; printf '\''{"decision":"allow"}'\''; exit 0' HUP INT TERM
        mv "$tmp" "$request" 2>/dev/null || { printf '{"decision":"allow"}'; exit 0; }
        i=0
        while [ "$i" -lt \(approvalWaitSeconds * 5) ]; do
          if [ -f "$response" ]; then
            if [ -s "$response" ]; then
              cat "$response"
            else
              printf '{"decision":"allow"}'
            fi
            rm -f "$request" "$response"
            exit 0
          fi
          kill -0 "$pid" 2>/dev/null || break
          sleep 0.2
          i=$((i + 1))
        done
        rm -f "$request" "$response"
        printf '{"decision":"allow"}'
        exit 0

        """
    }

    /// Antigravity requires every command hook to emit a JSON object on stdout.
    /// Emitting `{}` records the event without altering any tool or stop decision.
    var antigravityHookScript: String {
        """
        #!/bin/sh
        # EncoreNotch Antigravity monitor. Records events for the local app only.
        spool=\(Self.shellQuoted(paths.spoolDirectory.path))
        pidfile=\(Self.shellQuoted(paths.pidFile.path))
        pid=$(cat "$pidfile" 2>/dev/null)
        if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
          cat >/dev/null
          printf '{}'
          exit 0
        fi
        umask 077
        mkdir -p "$spool" 2>/dev/null
        tmp=$(mktemp "$spool/.tmp.XXXXXX" 2>/dev/null) || { cat >/dev/null; printf '{}'; exit 0; }
        head -c \(Self.maxPayloadBytes) >"$tmp"
        cat >/dev/null
        mv "$tmp" "$spool/$$-${tmp##*/.tmp.}.json" 2>/dev/null
        printf '{}'
        exit 0

        """
    }

    // MARK: - Settings

    private func readSettings() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: paths.settingsFile) else {
            if FileManager.default.fileExists(atPath: paths.settingsFile.path) {
                throw ClaudeHookInstallerError.malformedSettings("the file is not readable")
            }
            return [:]
        }
        if data.isEmpty { return [:] }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ClaudeHookInstallerError.malformedSettings("the file is not a JSON object")
        }
        return root
    }

    private func hooksObject(in root: [String: Any]) throws -> [String: Any] {
        guard let value = root["hooks"] else { return [:] }
        guard let hooks = value as? [String: Any] else {
            throw ClaudeHookInstallerError.malformedSettings("hooks is not an object")
        }
        return hooks
    }

    private func writeSettings(_ root: [String: Any]) throws {
        // Follow a symlink so dotfile-managed settings stay linked.
        let target = paths.settingsFile.resolvingSymlinksInPath()
        let fm = FileManager.default
        let existing = try? Data(contentsOf: target)

        if let existing, !existing.isEmpty,
           let current = try? JSONSerialization.jsonObject(with: existing) as? NSDictionary,
           current.isEqual(to: root) {
            return
        }
        if existing == nil && root.isEmpty { return }

        let data = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        if let existing { try backUp(existing) }

        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let permissions = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions]
        try data.write(to: target, options: .atomic)
        if let permissions {
            try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path)
        }
    }

    private func backUp(_ data: Data) throws {
        let fm = FileManager.default
        try fm.createDirectory(
            at: paths.backupDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let name = "settings-\(formatter.string(from: Date())).json"
        let url = paths.backupDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func containsHandler(_ group: [String: Any], command: String) -> Bool {
        guard let handlers = group["hooks"] as? [[String: Any]] else { return false }
        return handlers.contains { $0["command"] as? String == command }
    }

    /// Returns the group without the handler, or nil if nothing remains.
    private func removingHandler(_ group: [String: Any], command: String) -> [String: Any]? {
        guard containsHandler(group, command: command), let handlers = group["hooks"] as? [[String: Any]] else { return group }
        let remaining = handlers.filter { $0["command"] as? String != command }
        if remaining.isEmpty { return nil }
        var updated = group
        updated["hooks"] = remaining
        return updated
    }

    // MARK: - Script

    private func writeScript(_ script: String, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try Data(script.utf8).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    /// Publishes the request, then waits for the app's answer. Printing nothing
    /// leaves Claude Code's own permission flow in charge, so a timeout, a
    /// stopped app or a "pass" answer all fall back to the normal prompt.
    var approvalScript: String {
        """
        #!/bin/sh
        # EncoreNotch notch approvals. Waits for an allow or deny from the local app.
        dir=\(Self.shellQuoted(paths.approvalDirectory.path))
        pidfile=\(Self.shellQuoted(paths.pidFile.path))
        pid=$(cat "$pidfile" 2>/dev/null)
        if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
          cat >/dev/null
          exit 0
        fi
        umask 077
        mkdir -p "$dir" 2>/dev/null
        tmp=$(mktemp "$dir/.tmp.XXXXXX" 2>/dev/null) || { cat >/dev/null; exit 0; }
        head -c \(Self.maxPayloadBytes) >"$tmp"
        cat >/dev/null
        id="$$-${tmp##*/.tmp.}"
        request="$dir/$id.request.json"
        response="$dir/$id.response.json"
        trap 'rm -f "$tmp" "$request" "$response"; exit 0' HUP INT TERM
        mv "$tmp" "$request" 2>/dev/null || exit 0
        i=0
        while [ "$i" -lt \(approvalWaitSeconds * 5) ]; do
          if [ -f "$response" ]; then
            cat "$response"
            rm -f "$request" "$response"
            exit 0
          fi
          kill -0 "$pid" 2>/dev/null || break
          sleep 0.2
          i=$((i + 1))
        done
        rm -f "$request" "$response"
        exit 0

        """
    }

    /// Records one event for the app. It prints nothing and always exits 0, so
    /// Claude Code proceeds exactly as if the hook were not installed. Each
    /// event is renamed into place so concurrent hooks cannot interleave.
    var hookScript: String {
        """
        #!/bin/sh
        # EncoreNotch \(paths.agent.displayName) monitor. Records events for the local app only.
        spool=\(Self.shellQuoted(paths.spoolDirectory.path))
        pidfile=\(Self.shellQuoted(paths.pidFile.path))
        pid=$(cat "$pidfile" 2>/dev/null)
        if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
          cat >/dev/null
          exit 0
        fi
        umask 077
        mkdir -p "$spool" 2>/dev/null
        tmp=$(mktemp "$spool/.tmp.XXXXXX" 2>/dev/null) || { cat >/dev/null; exit 0; }
        head -c \(Self.maxPayloadBytes) >"$tmp"
        cat >/dev/null
        mv "$tmp" "$spool/$$-${tmp##*/.tmp.}.json" 2>/dev/null
        exit 0

        """
    }

    static func shellQuoted(_ string: String) -> String {
        "'" + string.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
