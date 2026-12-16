import Cocoa

// MARK: - One mascot per session

/// With several sessions open, each gets its own mascot doing what that session is doing. Tapping one shows its
/// title, model and effort; tapping again goes back.
final class Crowd {
    struct Member { var session: StatusModel.Session; var scene: Scene }
    private struct Info { var title = "", model = "", effort = "" }

    private let model: StatusModel
    private(set) var selected: String?
    /// The only session's color, when there's just one.
    private(set) var soleTint: CGColor?
    private var slots: [(x: ClosedRange<CGFloat>, id: String)] = []
    private var registry: (at: Double, names: [String: String], started: [String: Double]) = (-1e9, [:], [:])
    private var infoCache: (at: Double, id: String, info: Info)?

    init(model: StatusModel) { self.model = model }

    func deselect() { selected = nil }

    /// Returns true when the tap was on a mascot, or closed the one that was open.
    func tap(at x: CGFloat) -> Bool {
        if selected != nil { selected = nil; return true }
        guard let hit = slots.first(where: { $0.x.contains(x) }) else { return false }
        selected = hit.id
        return true
    }

    /// The session under a finger, else the open one.
    func session(at x: CGFloat) -> String? { selected ?? slots.first { $0.x.contains(x) }?.id }

    /// Draws the sessions and returns true, or returns false to leave it to the usual single mascot.
    func draw(_ c: CGContext, bounds: CGRect) -> Bool {
        slots = []
        soleTint = nil
        guard !model.isPreviewing else { return false }
        let all = members()
        if let id = selected {
            if let m = all.first(where: { $0.session.id == id }) { drawOpen(c, m, bounds); return true }
            selected = nil   // that session has ended
        }
        guard all.count > 1 else {
            soleTint = all.first?.scene.tint
            if let one = all.first { slots = [(bounds.minX...bounds.minX + 76, one.session.id)] }
            return false
        }

        // Everyone's done: confetti and an orange border.
        let party = all.allSatisfy { $0.scene.mood == .done }
        var row = all
        if party {
            let last = all.map(\.session.since).max() ?? 0
            Renderer.drawParty(c, bounds: bounds, t: Date().timeIntervalSince1970 - last)
        }
        let roomy = row.count <= 3
        let step: CGFloat = roomy && !party ? 70 : 48
        // Too many to fit: leave out the ones with the least going on.
        let fits = max(1, Int((bounds.width - 130) / step))
        if row.count > fits {
            let rank: [Mood: Int] = [.waiting: 0, .working: 1, .done: 2, .idle: 3]
            let keep = Set(row.indices.sorted { (rank[row[$0].scene.mood]!, $0) < (rank[row[$1].scene.mood]!, $1) }.prefix(fits))
            row = row.indices.filter(keep.contains).map { row[$0] }
        }
        for (i, m) in row.enumerated() {
            let x = bounds.minX + 4 + CGFloat(i) * step
            var sc = m.scene
            if party { sc.t += Double(i) * 0.16 }
            let box = CGRect(x: x, y: bounds.minY, width: step, height: bounds.height)
            Renderer.figure(c, bounds: box, clip: bounds, scene: sc, compact: !roomy)
            slots.append((x...x + step, m.session.id))
        }
        let (title, sub) = summary(all)
        Renderer.drawText(Scene(mood: .idle, t: 0, title: title, subtitle: sub),
                          x: bounds.minX + 4 + CGFloat(row.count) * step + 10, maxX: bounds.maxX - 6, bounds: bounds)
        return true
    }

    private func drawOpen(_ c: CGContext, _ m: Member, _ bounds: CGRect) {
        Renderer.figure(c, bounds: bounds, clip: bounds, scene: m.scene, compact: false)
        let i = info(m.session.id)
        let sub = [i.model, i.effort, m.scene.subtitle].filter { !$0.isEmpty }.joined(separator: " · ")
        var title = i.title
        if title.count > 28 { title = title.prefix(27).trimmingCharacters(in: .whitespaces) + "…" }
        Renderer.drawText(Scene(mood: .idle, t: 0, title: title, subtitle: sub),
                          x: bounds.minX + 80, maxX: bounds.maxX - 6, bounds: bounds)
    }

    private func summary(_ all: [Member]) -> (String, String) {
        func count(_ m: Mood) -> Int { all.filter { $0.scene.mood == m }.count }
        let working = count(.working), done = count(.done), idle = count(.idle)
        if let w = all.first(where: { $0.scene.mood == .waiting }) { return ("Needs you", info(w.session.id).title) }
        if done == all.count { return ("All done!", "\(done) sessions") }
        if working > 0 {
            return ("\(working) working", [done > 0 ? "\(done) done" : "", idle > 0 ? "\(idle) ready" : ""]
                .filter { !$0.isEmpty }.joined(separator: " · "))
        }
        if done > 0 { return ("\(done) done", "\(idle) ready") }
        return ("Ready", "\(idle) sessions waiting for your prompt")
    }

    // MARK: What each session is doing

    private func members() -> [Member] {
        refreshRegistry()
        let now = Date().timeIntervalSince1970
        let live = model.sessions.filter { s in
            // A terminal session that isn't in Claude Code's own list has been closed.
            let m = model.meta(s.id)
            return registry.names.isEmpty || registry.names[s.id] != nil || !(m.count > 7 && m[7] == "cli")
        }.sorted { (registry.started[$0.id] ?? 0, $0.id) < (registry.started[$1.id] ?? 0, $1.id) }

        func working(_ s: StatusModel.Session) -> Bool { s.state == "working" && now - s.updated < StatusModel.staleWorking }
        // Flags keep waving until the others are done too, and then for a minute.
        let anyBusy = live.contains { working($0) || $0.state == "waiting" }
        let lastDone = live.filter { $0.state == "done" }.map(\.since).max() ?? 0
        return live.map { s in
            var sc = Scene(mood: .idle, t: now - s.since, title: "", subtitle: "Ready")
            sc.tint = SessionColors.shared.tint(s.id)
            if s.state == "waiting" {
                sc.mood = .waiting; sc.subtitle = "Needs you"
            } else if working(s) {
                sc.mood = .working; sc.activity = Activity.from(tool: s.tool); sc.workSecs = now - s.workStart
                sc.subtitle = "Working \(StatusModel.duration(sc.workSecs))"
            } else if s.state == "done" {
                sc.subtitle = s.since > s.workStart ? "Done in \(StatusModel.duration(s.since - s.workStart))" : "Done"
                if s.since > model.seenDone, anyBusy || now - lastDone < StatusModel.doneHold { sc.mood = .done }
            }
            return Member(session: s, scene: sc)
        }
    }

    private static func json(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// Claude Code's list of running sessions (~/.claude/sessions/<pid>.json), which has the tab titles.
    private func refreshRegistry() {
        let now = CACurrentMediaTime()
        guard now - registry.at > 1 else { return }
        var names: [String: String] = [:], started: [String: Double] = [:]
        let dir = StatusModel.dir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("sessions")
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "json" {
            guard let j = Self.json(f), let id = j["sessionId"] as? String, let pid = j["pid"] as? Int,
                  kill(pid_t(pid), 0) == 0 else { continue }
            names[id] = j["name"] as? String ?? ""
            started[id] = (j["startedAt"] as? NSNumber)?.doubleValue ?? 0
        }
        registry = (now, names, started)
    }

    private func info(_ id: String) -> Info {
        let now = CACurrentMediaTime()
        if let c = infoCache, c.id == id, now - c.at < 1 { return c.info }
        let j = Self.json(StatusModel.dir.deletingLastPathComponent().appendingPathComponent("status/\(id).json")) ?? [:]
        let meta = model.meta(id)
        let names = [registry.names[id], j["session_name"] as? String, meta.count > 4 ? meta[4] : nil].compactMap { $0 }
        let info = Info(title: names.first { !$0.isEmpty } ?? "Claude Code",
                        model: (j["model"] as? [String: Any])?["display_name"] as? String ?? "",
                        effort: (j["effort"] as? [String: Any])?["level"] as? String ?? "")
        infoCache = (now, id, info)
        return info
    }
}
