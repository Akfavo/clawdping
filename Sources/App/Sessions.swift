import Foundation

/// Français si c'est la langue principale du Mac, sinon anglais.
let isFrench = Locale.preferredLanguages.first?.hasPrefix("fr") ?? false
func L(_ fr: String, _ en: String) -> String { isFrench ? fr : en }

struct Session {
    enum State: String { case idle, thinking, tool, waiting, done, error }

    let sid: String
    var state: State
    let cwd: String
    let detail: String
    let prompt: String
    let started: Double
    let finished: Double
    let updated: Double
    let transcript: String
    let host: String     // id de session de l'app Claude (local_…), vide si terminal
    let bundle: String   // bundle id de l'app qui a lancé Claude Code
    let perm: Bool       // attente d'une autorisation d'outil (detail = nom de l'outil)

    var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? "Claude Code" : name
    }
    var isRunning: Bool { state == .thinking || state == .tool || state == .waiting }
    var isWorking: Bool { state == .thinking || state == .tool }
    var isFinished: Bool { state == .done || state == .error }

    init?(dict d: [String: Any]) {
        guard let sid = d["sid"] as? String,
              let state = State(rawValue: d["state"] as? String ?? "") else { return nil }
        self.sid = sid
        self.state = state
        cwd = d["cwd"] as? String ?? ""
        detail = d["detail"] as? String ?? ""
        prompt = d["prompt"] as? String ?? ""
        updated = d["updated"] as? Double ?? 0
        started = d["started"] as? Double ?? updated
        finished = d["finished"] as? Double ?? 0
        transcript = d["transcript"] as? String ?? ""
        host = d["host"] as? String ?? ""
        bundle = d["bundle"] as? String ?? ""
        perm = d["perm"] as? Bool ?? false
    }

    func elapsed(now: Double) -> Double {
        max(0, (isFinished ? finished : now) - started)
    }

    /// Détail affiché quand la session t'attend.
    var waitingDetail: String {
        perm ? L("Autorisation : ", "Permission: ") + shortToolName(detail) : detail
    }

    /// Libellé court : « Réflexion », « Bash », « En attente »…
    var label: String {
        switch state {
        case .idle: return L("Prêt", "Idle")
        case .thinking: return L("Réflexion", "Thinking")
        case .tool: return detail.isEmpty ? L("Outil", "Tool") : shortToolName(detail)
        case .waiting: return L("Attend ta réponse", "Needs you")
        case .done: return L("Terminé", "Done")
        case .error: return L("Erreur API", "API error")
        }
    }
}

/// « mcp__serveur__get_deployment » → « get_deployment », coupé à 14 caractères.
func shortToolName(_ raw: String) -> String {
    var name = raw
    if name.hasPrefix("mcp__"), let last = name.components(separatedBy: "__").last, !last.isEmpty { name = last }
    return name.count > 14 ? String(name.prefix(13)) + "…" : name
}

func formatDuration(_ s: Double) -> String {
    let t = Int(s)
    if t < 60 { return "\(t)s" }
    if t < 3600 { return "\(t / 60)m" }
    return String(format: "%dh%02d", t / 3600, (t % 3600) / 60)
}

/// Lit ~/.clawdping/sessions et prévient quand le dossier change
/// (kqueue via DispatchSource : aucune scrutation, quasi zéro CPU au repos).
final class SessionStore {
    static let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".clawdping/sessions", isDirectory: true)

    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    var onChange: (() -> Void)?

    func start() {
        guard source == nil else { return }
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        let fd = open(Self.dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename, .extend], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            guard let self else { return }
            // Dossier supprimé ou déplacé : on le recrée et on surveille le nouveau.
            if let ev = src?.data, ev.contains(.delete) || ev.contains(.rename) {
                self.stop(); self.start()
            }
            self.scheduleReload()
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func scheduleReload() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.onChange?() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    func load() -> [Session] {
        let fm = FileManager.default
        let now = Date().timeIntervalSince1970
        guard let files = try? fm.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: nil) else { return [] }
        var out: [Session] = []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  var s = Session(dict: d) else { continue }
            let age = now - s.updated
            // Ménage : sessions abandonnées depuis plus de 2 jours.
            if age > 48 * 3600 { try? fm.removeItem(at: url); continue }
            // Session restée « en cours » ou « en attente » sans aucun événement depuis 3 h :
            // sans doute fermée (la fenêtre a été quittée sans SessionEnd).
            if s.isRunning && age > 3 * 3600 { s.state = .idle }
            out.append(s)
        }
        return out
    }

    /// Echap dans Claude Code ne déclenche pas le hook Stop : on regarde la fin
    /// du transcript pour repérer « [Request interrupted by user] ».
    func wasInterrupted(_ s: Session) -> Bool {
        guard !s.transcript.isEmpty,
              let attrs = try? FileManager.default.attributesOfItem(atPath: s.transcript),
              let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970,
              mtime > s.updated + 0.5,
              let fh = FileHandle(forReadingAtPath: s.transcript) else { return false }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        try? fh.seek(toOffset: size > 4096 ? size - 4096 : 0)
        guard let data = try? fh.readToEnd(), let tail = String(data: data, encoding: .utf8) else { return false }
        guard let lastLine = tail.split(separator: "\n").last else { return false }
        return lastLine.contains("Request interrupted by user")
    }

    func setState(_ sid: String, _ state: Session.State) {
        let url = Self.dir.appendingPathComponent("\(sid).json")
        guard let data = try? Data(contentsOf: url),
              var d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        d["state"] = state.rawValue
        d["detail"] = ""
        d["updated"] = Date().timeIntervalSince1970
        if let out = try? JSONSerialization.data(withJSONObject: d) { try? out.write(to: url, options: .atomic) }
    }

    func remove(_ sid: String) {
        try? FileManager.default.removeItem(at: Self.dir.appendingPathComponent("\(sid).json"))
    }
}
