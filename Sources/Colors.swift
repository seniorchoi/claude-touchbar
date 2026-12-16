import Cocoa

// MARK: - A color per session, on its mascot and its iTerm tab

/// Each terminal tab running Claude Code gets the first color no other one is using, and keeps it until Claude quits
/// there (a tab, not a session: /clear starts a new session in the same tab).
final class SessionColors {
    static let shared = SessionColors()
    /// iTerm's own tab colors, strong enough for the black Touch Bar. The first is close to Claude's.
    static let palette: [UInt32] = [0xE9873F, 0x5B9DF5, 0x9CCB4B, 0xB684DB, 0xF2D34F, 0xEC5F5A, 0x9A9A9A]

    private var bySession: [String: Int] = [:]
    /// tty -> color. Saved, so colors survive a restart of this app.
    private var byTab = UserDefaults.standard.dictionary(forKey: "tabColors") as? [String: Int] ?? [:]
    private var painted: [String: Int] = [:]
    private var lastLook = -1e9

    func tint(_ session: String?) -> CGColor? {
        session.flatMap { bySession[$0] }.map { i in
            let v = Self.palette[i % Self.palette.count]
            return CGColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        }
    }

    func tick(model: StatusModel) {
        let now = CACurrentMediaTime()
        guard now - lastLook > 1 else { return }
        lastLook = now
        let dir = StatusModel.dir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("sessions")
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        var live: [(id: String, tty: String, started: Double)] = []
        for f in files where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let id = j["sessionId"] as? String, let pid = j["pid"] as? Int, let tty = Self.tty(of: pid_t(pid)) else { continue }
            live.append((id, tty, (j["startedAt"] as? NSNumber)?.doubleValue ?? 0))
        }
        live.sort { $0.started < $1.started }

        let before = byTab
        let open = Set(live.map(\.tty))
        for tty in byTab.keys where !open.contains(tty) {
            byTab[tty] = nil
            painted[tty] = nil
            Self.paint(tty, nil)
        }
        bySession = [:]
        for s in live {
            if byTab[s.tty] == nil {
                let uses = Dictionary(grouping: byTab.values, by: { $0 }).mapValues(\.count)
                byTab[s.tty] = Self.palette.indices.min { (uses[$0] ?? 0, $0) < (uses[$1] ?? 0, $1) }
            }
            let color = byTab[s.tty]!
            bySession[s.id] = color
            let meta = model.meta(s.id)
            if painted[s.tty] != color, meta.count > 2, meta[2] == "com.googlecode.iterm2" {
                painted[s.tty] = color
                Self.paint(s.tty, Self.palette[color])
            }
        }
        if byTab != before { UserDefaults.standard.set(byTab, forKey: "tabColors") }
    }

    /// Asks iTerm to color the tab (nil: back to normal), with its own escape codes.
    private static func paint(_ tty: String, _ color: UInt32?) {
        let codes = color.map { v in
            [("red", v >> 16 & 0xFF), ("green", v >> 8 & 0xFF), ("blue", v & 0xFF)]
                .map { "\u{1b}]6;1;bg;\($0.0);brightness;\($0.1)\u{7}" }.joined()
        } ?? "\u{1b}]6;1;bg;*;default\u{7}"
        let fd = Darwin.open("/dev/" + tty, O_WRONLY | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { return }   // the tab is gone
        let bytes = Array(codes.utf8)   // in one write, so it can't land in the middle of Claude's own output
        _ = Darwin.write(fd, bytes, bytes.count)
        Darwin.close(fd)
    }

    private static func tty(of pid: pid_t) -> String? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.e_tdev != UInt32.max,
              let name = devname(dev_t(bitPattern: info.e_tdev), S_IFCHR) else { return nil }
        let s = String(cString: name)
        return s.hasPrefix("ttys") ? s : nil
    }
}
