import AppKit
import ServiceManagement
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store = SessionStore()
    private let menu = NSMenu()
    private let defaults = UserDefaults.standard

    private var sessions: [Session] = []
    private var previous: [String: Session.State] = [:]
    private var loadedOnce = false
    private var timer: Timer?
    private var frame = 0
    private var ticks = 0
    private var lastTitle = ""
    private var lastImageKey = ""
    private var imageCache: [String: NSImage] = [:]
    private var shownLabel = ""          // libellé d'outil affiché (gardé quelques secondes)
    private var labelSince: Double = 0
    private var holdWidth: CGFloat = 0   // largeur figée pendant que Claude travaille
    private var flashUntil: Double = 0   // « Terminé » bref quand tu es déjà sur Claude

    /// sid → horodatage de fin déjà vu (pour la pastille « 1 »). Gardé en mémoire, écrit seulement quand il change.
    private lazy var seen: [String: Double] = defaults.dictionary(forKey: "seen") as? [String: Double] ?? [:] {
        didSet { if seen != oldValue { defaults.set(seen, forKey: "seen") } }
    }
    private var showText: Bool { defaults.object(forKey: "showText") as? Bool ?? true }
    private var notifEnabled: Bool { defaults.object(forKey: "notifications") as? Bool ?? true }
    private var animationEnabled: Bool { defaults.object(forKey: "animation") as? Bool ?? true }
    /// « clawd » (sons 8-bit de l'app), « system » (son macOS par défaut) ou « none ».
    private var soundStyle: String {
        if let v = defaults.string(forKey: "soundStyle") { return v }
        return (defaults.object(forKey: "sound") as? Bool ?? true) ? "clawd" : "none"
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem.button?.imagePosition = .imageLeft
        menu.delegate = self
        // Clic gauche : ouvre Claude Code sur la bonne session. Clic droit / ctrl-clic : menu.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Premier lancement : ouverture automatique au démarrage du Mac (désactivable dans le menu).
        // L'app a pu changer de dossier (~/Applications → /Applications) : on réinscrit si c'était voulu.
        if !defaults.bool(forKey: "loginConfigured") {
            defaults.set(true, forKey: "loginConfigured")
            defaults.set(true, forKey: "loginWanted")
        } else if defaults.object(forKey: "loginWanted") == nil {
            defaults.set(true, forKey: "loginWanted")
        }
        if defaults.bool(forKey: "loginWanted") && SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }

        // Quand tu passes sur Claude (ou le terminal d'une session), ses tâches terminées sont « vues ».
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.markFrontmostSeen() }

        store.onChange = { [weak self] in self?.reload() }
        store.start()
        reload()

        refreshHookBinary()
        // Premier lancement : propose d'installer les hooks (sans eux, l'app ne voit rien).
        if !defaults.bool(forKey: "onboarded") {
            defaults.set(true, forKey: "onboarded")
            if !hooksInstalled {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.installHooks() }
            }
        }
    }

    // MARK: - Données

    private func reload() {
        sessions = store.load()
        var next: [String: Session.State] = [:]
        for s in sessions {
            next[s.sid] = s.state
            if loadedOnce, let old = previous[s.sid], old != s.state { transition(s, from: old) }
        }
        previous = next
        loadedOnce = true
        // oublie les « vus » des sessions disparues
        let ids = Set(sessions.map(\.sid))
        let pruned = seen.filter { ids.contains($0.key) }
        if pruned.count != seen.count { seen = pruned }
        markFrontmostSeen()
    }

    /// App qui affiche la session : l'app Claude, ou le terminal qui l'a lancée.
    private func appBundle(_ s: Session) -> String? {
        if !s.bundle.isEmpty { return s.bundle }
        return s.host.isEmpty ? nil : "com.anthropic.claudefordesktop"
    }

    private func isOnScreen(_ s: Session) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return appBundle(s) == front
    }

    private func markFrontmostSeen() {
        let visible = unseen.filter(isOnScreen)
        if !visible.isEmpty {
            let now = Date().timeIntervalSince1970
            if visible.contains(where: { now - $0.finished < 10 }) {
                flashUntil = now + 4
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { [weak self] in self?.render() }
            }
            var s = seen
            for x in visible { s[x.sid] = x.finished }
            seen = s
        }
        render()
    }

    private func transition(_ s: Session, from old: Session.State) {
        let wasRunning = old == .thinking || old == .tool || old == .waiting
        if isOnScreen(s) { return } // tu es déjà dessus : pas de notification
        switch s.state {
        case .done where wasRunning:
            notify(.done, "✅ \(s.project) — " + L("terminé", "done"), "\(formatDuration(s.elapsed(now: s.finished)))" + (s.prompt.isEmpty ? "" : " · \(s.prompt)"))
        case .error where wasRunning:
            notify(.error, "⚠️ \(s.project) — " + L("erreur", "error"), L("Claude Code s'est arrêté sur une erreur API.", "Claude Code stopped on an API error."))
        case .waiting:
            notify(.waiting, "✋ \(s.project) — " + L("attend ta réponse", "needs you"), s.detail.isEmpty ? L("Claude Code a besoin de toi.", "Claude Code is waiting for you.") : s.waitingDetail)
        default: break
        }
    }

    /// Volume des sons Clawd, de 0,25 à 1 (le son macOS suit le volume du Mac).
    private var soundVolume: Float {
        let v = defaults.object(forKey: "soundVolume") as? Double ?? 1
        return Float(min(max(v, 0.1), 1))
    }

    private func soundFile(_ kind: Session.State) -> String {
        switch kind {
        case .waiting: return "clawd-waiting.wav"
        case .error: return "clawd-error.wav"
        default: return "clawd-done.wav"
        }
    }

    private var currentSound: NSSound?   // garde le son en vie pendant la lecture
    private func playClawd(_ kind: Session.State) {
        let name = (soundFile(kind) as NSString).deletingPathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return }
        currentSound?.stop()
        currentSound = NSSound(contentsOf: url, byReference: true)
        currentSound?.volume = soundVolume
        currentSound?.play()
    }

    private func notify(_ kind: Session.State, _ title: String, _ body: String) {
        guard notifEnabled else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        switch soundStyle {
        case "clawd": playClawd(kind)   // joué par l'app : macOS retombe sinon sur son son par défaut
        case "system": c.sound = .default
        default: break
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler handler: @escaping (UNNotificationPresentationOptions) -> Void) {
        handler([.banner, .sound])
    }

    // MARK: - Barre de menus

    private var unseen: [Session] {
        let seen = self.seen
        return sessions.filter { $0.isFinished && seen[$0.sid] != $0.finished }
    }

    private func render() {
        let now = Date().timeIntervalSince1970
        let waiting = sessions.filter { $0.state == .waiting }
        let working = sessions.filter(\.isWorking)
        let unseen = self.unseen

        var badge: Mascot.Badge = .none
        var title = ""
        var animate = false

        if !waiting.isEmpty {
            badge = .alert
            title = waiting.count == 1 ? L("Attend ta réponse", "Needs you") : L("\(waiting.count) attendent", "\(waiting.count) need you")
            animate = !working.isEmpty && animationEnabled
        } else if !working.isEmpty {
            animate = animationEnabled
            let longest = working.map { $0.elapsed(now: now) }.max() ?? 0
            // Le libellé (Réflexion, Bash, Read…) ne change pas plus d'une fois toutes les 3 s.
            let candidate = working[0].label
            if candidate != shownLabel && (now - labelSince >= 3 || shownLabel.isEmpty) {
                shownLabel = candidate; labelSince = now
            }
            title = working.count == 1 ? "\(shownLabel) · \(formatDuration(longest))"
                                       : L("\(working.count) en cours", "\(working.count) running") + " · \(formatDuration(longest))"
            if !unseen.isEmpty { badge = .count(unseen.count, .systemGreen) }
        } else if !unseen.isEmpty {
            badge = .count(unseen.count, unseen.contains { $0.state == .error } ? .systemOrange : .systemGreen)
            title = unseen.count == 1 ? (unseen[0].state == .error ? L("Erreur", "Error") : L("Terminé", "Done")) : L("\(unseen.count) terminés", "\(unseen.count) done")
        } else if now < flashUntil {
            title = L("Terminé ✓", "Done ✓")
        }

        let dim = waiting.isEmpty && working.isEmpty && unseen.isEmpty && now >= flashUntil
        let f = animate ? frame : 0
        let key = "\(f)|\(badge)|\(dim)"
        if key != lastImageKey {
            lastImageKey = key
            if imageCache.count > 40 { imageCache.removeAll() }
            let img = imageCache[key] ?? Mascot.image(frame: f, badge: badge, dim: dim)
            imageCache[key] = img
            statusItem.button?.image = img
        }
        let shown = showText ? title : ""
        if shown != lastTitle {
            lastTitle = shown
            statusItem.button?.attributedTitle = NSAttributedString(
                string: shown.isEmpty ? "" : " " + shown,
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
        }
        statusItem.button?.toolTip = title.isEmpty ? "Clawdping" : title

        // Largeur stable pendant le travail : elle peut grandir, jamais rétrécir, jusqu'à la fin.
        let busy = !waiting.isEmpty || !working.isEmpty
        if working.isEmpty { shownLabel = "" }
        if busy, let b = statusItem.button {
            let need = ceil(b.fittingSize.width)
            if need > holdWidth { holdWidth = need }
            if statusItem.length != holdWidth { statusItem.length = holdWidth }
        } else if holdWidth != 0 {
            holdWidth = 0
            statusItem.length = NSStatusItem.variableLength
        }

        updateTimer(running: !waiting.isEmpty || !working.isEmpty, animate: animate)
    }

    private func updateTimer(running: Bool, animate: Bool) {
        // Timer uniquement quand Claude travaille ; 1 s si animé, sinon 5 s. Rien au repos.
        let interval = animate ? 1.0 : 5.0
        if !running { timer?.invalidate(); timer = nil; return }
        if let t = timer, t.timeInterval == interval { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        frame ^= 1
        ticks += 1
        // toutes les ~5 s : détecte les interruptions (Echap) non signalées par les hooks
        if timer?.timeInterval == 5.0 || ticks % 5 == 0 {
            var changed = false
            for s in sessions where s.isRunning && store.wasInterrupted(s) {
                store.setState(s.sid, .idle)
                changed = true
            }
            if changed { return } // le watcher rechargera
        }
        render()
    }

    // MARK: - Menu

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        let now = Date().timeIntervalSince1970

        let order: (Session) -> Int = { s in
            switch s.state {
            case .waiting: return 0
            case .thinking, .tool: return 1
            case .done, .error: return 2
            case .idle: return 3
            }
        }
        let list = sessions.sorted { (order($0), -$0.updated) < (order($1), -$1.updated) }
        let unseenIDs = Set(unseen.map(\.sid))

        if list.isEmpty {
            menu.addItem(disabled(L("Aucune session Claude Code", "No Claude Code sessions")))
        } else {
            menu.addItem(disabled(L("Sessions Claude Code", "Claude Code sessions")))
            for s in list.prefix(12) {
                let dot: String
                switch s.state {
                case .waiting: dot = "🔴"
                case .thinking, .tool: dot = "🟠"
                case .done: dot = unseenIDs.contains(s.sid) ? "🟢" : "✅"
                case .error: dot = "⚠️"
                case .idle: dot = "⚪️"
                }
                var status = s.label
                if s.isRunning || s.isFinished { status += " · \(formatDuration(s.elapsed(now: now)))" }
                if s.isFinished { status += " · " + L("il y a \(formatDuration(now - s.finished))", "\(formatDuration(now - s.finished)) ago") }
                let item = NSMenuItem(title: "\(dot)  \(s.project) — \(status)", action: #selector(openSession(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = s.sid
                let sub = s.state == .waiting ? s.waitingDetail : s.prompt
                if !sub.isEmpty {
                    if #available(macOS 14.4, *) { item.subtitle = sub } else { item.toolTip = sub }
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        if !unseenIDs.isEmpty { menu.addItem(action(L("Tout marquer comme vu", "Mark all as seen"), #selector(markAllSeen))) }
        if sessions.contains(where: { !$0.isRunning }) {
            menu.addItem(action(L("Retirer les sessions terminées", "Clear finished sessions"), #selector(clearFinished)))
        }
        menu.addItem(toggle(L("Afficher le texte", "Show text"), showText, #selector(toggleText)))
        menu.addItem(toggle(L("Animer la mascotte", "Animate mascot"), animationEnabled, #selector(toggleAnimation)))
        menu.addItem(toggle(L("Notifications", "Notifications"), notifEnabled, #selector(toggleNotif)))
        let soundItem = NSMenuItem(title: L("Son", "Sound"), action: nil, keyEquivalent: "")
        let sm = NSMenu()
        for (key, title) in [("clawd", "Clawd (8-bit)"), ("system", L("Son macOS", "macOS sound")), ("none", L("Aucun", "None"))] {
            let i = toggle(title, soundStyle == key, #selector(pickSound(_:)))
            i.representedObject = key
            sm.addItem(i)
        }
        // Volume des sons Clawd (le son macOS suit le volume du Mac, on ne peut pas le régler ici).
        sm.addItem(.separator())
        sm.addItem(disabled(L("Volume", "Volume")))
        for (pct, title) in [(25, L("Faible", "Low")), (50, L("Moyen", "Medium")), (75, L("Fort", "Loud")), (100, L("Maximum", "Max"))] {
            let i = toggle("\(title)  \(pct) %", Int((soundVolume * 100).rounded()) == pct, #selector(pickVolume(_:)))
            i.representedObject = pct
            i.isEnabled = soundStyle == "clawd"
            sm.addItem(i)
        }
        sm.autoenablesItems = false
        soundItem.submenu = sm
        menu.addItem(soundItem)
        menu.addItem(toggle(L("Ouvrir au démarrage du Mac", "Open at login"), SMAppService.mainApp.status == .enabled, #selector(toggleLogin)))
        menu.addItem(.separator())
        if hooksInstalled {
            menu.addItem(disabled(L("Hooks Claude Code installés ✓", "Claude Code hooks installed ✓")))
            menu.addItem(action(L("Désinstaller les hooks…", "Uninstall hooks…"), #selector(uninstallHooks)))
        } else {
            menu.addItem(action(L("Installer les hooks Claude Code…", "Install Claude Code hooks…"), #selector(installHooks)))
        }
        menu.addItem(action(L("À propos de Clawdping", "About Clawdping"), #selector(about)))
        menu.addItem(action(L("Quitter", "Quit"), #selector(quit), key: "q"))
    }

    func menuDidClose(_ menu: NSMenu) { markAllSeen() }

    private func disabled(_ t: String) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.isEnabled = false; return i
    }
    private func action(_ t: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: t, action: sel, keyEquivalent: key); i.target = self; return i
    }
    private func toggle(_ t: String, _ on: Bool, _ sel: Selector) -> NSMenuItem {
        let i = action(t, sel); i.state = on ? .on : .off; return i
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        open(bestSession())
        return false
    }

    @objc private func statusClicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        open(bestSession())
        markAllSeen()
    }

    /// La session la plus utile à ouvrir : celle qui t'attend, sinon la dernière terminée
    /// non vue, sinon celle qui travaille, sinon la plus récente.
    private func bestSession() -> Session? {
        let unseenIDs = Set(unseen.map(\.sid))
        let byRecent = sessions.sorted { $0.updated > $1.updated }
        return byRecent.first { $0.state == .waiting }
            ?? byRecent.first { unseenIDs.contains($0.sid) }
            ?? byRecent.first(where: \.isWorking)
            ?? byRecent.first
    }

    private func open(_ s: Session?) {
        let ws = NSWorkspace.shared
        if let s, s.host.isEmpty, !s.bundle.isEmpty, s.bundle != "com.anthropic.claudefordesktop",
           let app = ws.urlForApplication(withBundleIdentifier: s.bundle) {
            // Session lancée dans un terminal : on ramène ce terminal au premier plan.
            ws.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        let target = (s?.host.isEmpty == false) ? s!.host : "last"
        if let url = URL(string: "claude://code/continue?session=\(target)") { ws.open(url) }
    }

    @objc private func openSession(_ item: NSMenuItem) {
        guard let sid = item.representedObject as? String else { return }
        open(sessions.first { $0.sid == sid })
    }

    @objc private func markAllSeen() {
        let u = unseen
        guard !u.isEmpty else { return }
        var s = seen
        for x in u { s[x.sid] = x.finished }
        seen = s
        render()
    }

    @objc private func clearFinished() {
        for s in sessions where !s.isRunning { store.remove(s.sid) }
    }

    @objc private func toggleText() { defaults.set(!showText, forKey: "showText"); render() }
    @objc private func toggleAnimation() { defaults.set(!animationEnabled, forKey: "animation"); render() }
    @objc private func toggleNotif() { defaults.set(!notifEnabled, forKey: "notifications") }
    @objc private func pickSound(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String else { return }
        defaults.set(key, forKey: "soundStyle")
        // aperçu
        switch key {
        case "clawd":
            playClawd(.done)
        case "system": NSSound.beep()
        default: break
        }
    }

    @objc private func pickVolume(_ item: NSMenuItem) {
        guard let pct = item.representedObject as? Int else { return }
        defaults.set(Double(pct) / 100, forKey: "soundVolume")
        playClawd(.done) // aperçu au nouveau volume
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister(); defaults.set(false, forKey: "loginWanted")
            } else {
                try SMAppService.mainApp.register(); defaults.set(true, forKey: "loginWanted")
            }
        } catch { alert(L("Impossible de changer l'ouverture au démarrage", "Could not change the login setting"), error.localizedDescription) }
    }

    // MARK: - Hooks

    private static let hookDest = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".clawdping/bin/clawdping-hook")

    private var hooksInstalled: Bool {
        let settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        guard let txt = try? String(contentsOf: settings, encoding: .utf8) else { return false }
        return txt.contains("clawdping-hook") && FileManager.default.isExecutableFile(atPath: Self.hookDest.path)
    }

    @objc private func installHooks() {
        let a = NSAlert()
        a.messageText = L("Installer les hooks Claude Code ?", "Install the Claude Code hooks?")
        a.informativeText = L(
            "Clawdping ajoute un petit hook dans ~/.claude/settings.json pour savoir quand Claude réfléchit, attend ou a fini. Une sauvegarde du fichier est faite avant (settings.json.bak-clawdping). Tout reste sur ton Mac : rien n'est envoyé sur Internet.\n\nLes sessions Claude Code déjà ouvertes doivent être relancées pour être suivies.",
            "Clawdping adds a small hook to ~/.claude/settings.json so it knows when Claude is thinking, waiting or done. The file is backed up first (settings.json.bak-clawdping). Everything stays on your Mac: nothing is sent anywhere.\n\nClaude Code sessions that are already open need a restart to be tracked.")
        a.addButton(withTitle: L("Installer", "Install"))
        a.addButton(withTitle: L("Plus tard", "Later"))
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        guard let bundled = Bundle.main.url(forAuxiliaryExecutable: "clawdping-hook") else {
            alert(L("Hook introuvable dans l'app", "Hook missing from the app"), ""); return
        }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: Self.hookDest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: Self.hookDest)
            try fm.copyItem(at: bundled, to: Self.hookDest)
            let p = Process()
            p.executableURL = Self.hookDest
            p.arguments = ["--install"]
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 { alert(L("L'installation a échoué", "Install failed"), L("~/.claude/settings.json n'a pas pu être modifié.", "~/.claude/settings.json could not be changed.")) }
            store.start()
        } catch { alert(L("L'installation a échoué", "Install failed"), error.localizedDescription) }
    }

    /// Après une mise à jour de l'app, recopie le hook s'il a changé (les hooks restent en place).
    private func refreshHookBinary() {
        guard hooksInstalled, let bundled = Bundle.main.url(forAuxiliaryExecutable: "clawdping-hook") else { return }
        let fm = FileManager.default
        let a = fm.contents(atPath: bundled.path), b = fm.contents(atPath: Self.hookDest.path)
        guard a != nil, a != b else { return }
        let tmp = Self.hookDest.appendingPathExtension("new")
        try? fm.removeItem(at: tmp)
        guard (try? fm.copyItem(at: bundled, to: tmp)) != nil else { return }
        _ = try? fm.replaceItemAt(Self.hookDest, withItemAt: tmp)
    }

    @objc private func uninstallHooks() {
        let a = NSAlert()
        a.messageText = L("Désinstaller les hooks ?", "Uninstall the hooks?")
        a.informativeText = L(
            "Retire les hooks de Clawdping de ~/.claude/settings.json. Pour supprimer complètement l'app ensuite : quitte-la et mets Clawdping.app à la corbeille.",
            "Removes Clawdping's hooks from ~/.claude/settings.json. To remove the app completely afterwards, quit it and move Clawdping.app to the Trash.")
        a.addButton(withTitle: L("Désinstaller", "Uninstall"))
        a.addButton(withTitle: L("Annuler", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let p = Process()
        p.executableURL = Self.hookDest
        p.arguments = ["--uninstall"]
        do { try p.run(); p.waitUntilExit() } catch { alert(L("Échec", "Failed"), error.localizedDescription); return }
        // On arrête de surveiller avant d'effacer, pour ne pas recréer le dossier aussitôt.
        store.stop()
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".clawdping")
        try? FileManager.default.removeItem(at: home)
        reload()
    }

    @objc private func about() {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let a = NSAlert()
        a.messageText = "Clawdping \(v)"
        a.informativeText = L(
            "Clawd te fait signe quand Claude Code a fini ou t'attend.\nClic gauche : ouvre la bonne session. Clic droit : menu.\n\nGratuit et open source. Projet indépendant, non affilié à Anthropic.",
            "Clawd pings you when Claude Code is done or needs you.\nLeft click: open the right session. Right click: menu.\n\nFree and open source. Independent project, not affiliated with Anthropic.")
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "GitHub")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertSecondButtonReturn, let u = URL(string: "https://github.com/Akfavo/clawdping") {
            NSWorkspace.shared.open(u)
        }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
