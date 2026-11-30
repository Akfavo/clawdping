// clawdping-hook — appelé par les hooks Claude Code.
// Lit le JSON de l'événement sur stdin et écrit l'état de la session dans
// ~/.clawdping/sessions/<session_id>.json. Ne fait jamais échouer Claude :
// toujours exit 0, aucune sortie.
//
//   clawdping-hook                 → mode hook (stdin)
//   clawdping-hook --install       → ajoute les hooks dans ~/.claude/settings.json
//   clawdping-hook --uninstall     → les retire

import Foundation

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let sessionsDir = home.appendingPathComponent(".clawdping/sessions", isDirectory: true)
// resolvingSymlinks : si settings.json est un lien (dotfiles), on écrit dans le vrai fichier sans casser le lien.
let settingsURL = home.appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath()

let trackedEvents = [
    "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
    "PermissionRequest", "Notification", "Stop", "StopFailure", "SessionEnd",
]
let eventsWithMatcher: Set<String> = ["PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest"]

// MARK: - Installation des hooks

func isOurs(_ group: Any) -> Bool {
    guard let g = group as? [String: Any], let hooks = g["hooks"] as? [[String: Any]] else { return false }
    // « cctrack-hook » : ancien nom (Claude Tracker), retiré lui aussi à l'installation.
    return hooks.contains { h in
        let c = h["command"] as? String ?? ""
        return c.contains("clawdping-hook") || c.contains("cctrack-hook")
    }
}

func editSettings(install: Bool, command: String) -> Int32 {
    var root: [String: Any] = [:]
    if let data = try? Data(contentsOf: settingsURL), !data.isEmpty {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            FileHandle.standardError.write("~/.claude/settings.json is not valid JSON, nothing was changed.\n".data(using: .utf8)!)
            return 1
        }
        root = obj
        let backup = settingsURL.appendingPathExtension("bak-clawdping")
        try? fm.removeItem(at: backup)
        try? fm.copyItem(at: settingsURL, to: backup)
    }
    var hooks = root["hooks"] as? [String: Any] ?? [:]
    for event in trackedEvents {
        var groups = (hooks[event] as? [Any] ?? []).filter { !isOurs($0) }
        if install {
            var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
            if eventsWithMatcher.contains(event) { group["matcher"] = "*" }
            groups.append(group)
        }
        if groups.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = groups }
    }
    if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
    do {
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try out.write(to: settingsURL, options: .atomic)
    } catch {
        FileHandle.standardError.write("Could not write settings: \(error)\n".data(using: .utf8)!)
        return 1
    }
    print(install ? "Hooks installed in \(settingsURL.path)" : "Hooks removed from \(settingsURL.path)")
    return 0
}

let args = CommandLine.arguments
if args.count > 1 {
    let selfPath = URL(fileURLWithPath: args[0]).standardizedFileURL.path
    switch args[1] {
    case "--install": exit(editSettings(install: true, command: "'\(selfPath)'"))
    case "--uninstall": exit(editSettings(install: false, command: ""))
    default: exit(0)
    }
}

// MARK: - Mode hook

let input = FileHandle.standardInput.readDataToEndOfFile()
guard let ev = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
      let rawID = ev["session_id"] as? String,
      let event = ev["hook_event_name"] as? String
else { exit(0) }

let sid = String(rawID.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" })
guard !sid.isEmpty else { exit(0) }
let file = sessionsDir.appendingPathComponent("\(sid).json")
let now = Date().timeIntervalSince1970

if event == "SessionEnd" {
    try? fm.removeItem(at: file)
    exit(0)
}

var s: [String: Any] = (try? Data(contentsOf: file)).flatMap {
    (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any]
} ?? [:]
let previous = s["state"] as? String ?? "idle"
let isRunning = previous == "thinking" || previous == "tool" || previous == "waiting"

func truncate(_ text: String, _ n: Int) -> String {
    let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    return flat.count > n ? String(flat.prefix(n - 1)) + "…" : flat
}

func startRunIfNeeded() {
    if !isRunning { s["started"] = now; s.removeValue(forKey: "finished") }
}

switch event {
case "SessionStart":
    if !isRunning && s["state"] == nil { s["state"] = "idle" }
case "UserPromptSubmit":
    s["state"] = "thinking"
    s["started"] = now
    s.removeValue(forKey: "finished")
    s["detail"] = ""
    if let p = ev["prompt"] as? String { s["prompt"] = truncate(p, 90) }
case "PreToolUse":
    startRunIfNeeded()
    s["state"] = "tool"
    s["detail"] = ev["tool_name"] as? String ?? "Tool"
case "PostToolUse", "PostToolUseFailure":
    startRunIfNeeded()
    s["state"] = "thinking"
    s["detail"] = ""
case "PermissionRequest":
    startRunIfNeeded()
    s["state"] = "waiting"
    s["detail"] = ev["tool_name"] as? String ?? "tool"
    s["perm"] = true
case "Notification":
    let type = ev["notification_type"] as? String ?? ""
    let msg = ev["message"] as? String ?? ""
    let needsUser = type == "permission_prompt" || type == "elicitation_dialog"
        || (type.isEmpty && msg.lowercased().contains("permission"))
    guard needsUser else { exit(0) }
    startRunIfNeeded()
    s["state"] = "waiting"
    s["detail"] = truncate(msg, 90)
    s["perm"] = false
case "Stop", "StopFailure":
    s["state"] = event == "Stop" ? "done" : "error"
    s["finished"] = now
    s["detail"] = ""
default:
    exit(0)
}

s["sid"] = sid
s["updated"] = now
if let cwd = ev["cwd"] as? String { s["cwd"] = cwd }
if let t = ev["transcript_path"] as? String { s["transcript"] = t }
// D'où vient la session : app Claude (id local_… pour le lien direct) ou terminal (bundle id de l'app).
let env = ProcessInfo.processInfo.environment
if let h = env["CLAUDE_CODE_HOST_SESSION_ID"], h.hasPrefix("local_") { s["host"] = h }
if let e = env["CLAUDE_CODE_ENTRYPOINT"] { s["entry"] = e }
if let b = env["__CFBundleIdentifier"] { s["bundle"] = b }

do {
    try fm.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
    let data = try JSONSerialization.data(withJSONObject: s)
    try data.write(to: file, options: .atomic)
} catch {}
exit(0)
