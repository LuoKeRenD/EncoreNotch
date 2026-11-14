import Foundation

/// One-line descriptions of what an agent is doing, for the notch. Only a
/// short line is kept from a prompt or tool input; tool output is never read.
enum ActivitySummary {
    static let maxLength = 100

    /// The first non-empty line, shortened.
    static func line(_ text: String?) -> String? {
        guard let text else { return nil }
        let first = text.split(whereSeparator: \.isNewline)
            .lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        guard let first else { return nil }
        return first.count > maxLength ? String(first.prefix(maxLength - 1)) + "…" : first
    }

    /// What a tool call does: the command, the files, the pattern or address.
    static func tool(_ name: String?, input: Any?) -> String? {
        guard let input = input as? [String: Any] else { return nil }
        func string(_ key: String) -> String? {
            if let value = input[key] as? String { return value }
            // Codex can pass a command as an argument list.
            if let parts = input[key] as? [String] { return parts.joined(separator: " ") }
            return nil
        }
        func fileName(_ path: String?) -> String? {
            path.map { URL(fileURLWithPath: $0).lastPathComponent }
        }

        switch name {
        case "Bash", "PowerShell", "Monitor":
            return line(string("command"))
        case "apply_patch":
            // The command is the patch; name the files it touches.
            let files = (string("command") ?? "")
                .split(whereSeparator: \.isNewline)
                .compactMap { line -> String? in
                    for prefix in ["*** Add File: ", "*** Update File: ", "*** Delete File: "] where line.hasPrefix(prefix) {
                        return fileName(String(line.dropFirst(prefix.count)))
                    }
                    return nil
                }
            return files.isEmpty ? nil : line(files.joined(separator: ", "))
        case "Read", "Write", "Edit", "MultiEdit", "NotebookEdit":
            return line(fileName(string("file_path") ?? string("notebook_path") ?? string("path")))
        case "Grep", "Glob":
            return line(string("pattern"))
        case "WebFetch":
            return line(string("url"))
        case "WebSearch":
            return line(string("query"))
        case "AskUserQuestion":
            let first = (input["questions"] as? [[String: Any]])?.first?["question"] as? String
            return line(first)
        default:
            return line(string("description") ?? string("prompt") ?? string("query"))
        }
    }
}
