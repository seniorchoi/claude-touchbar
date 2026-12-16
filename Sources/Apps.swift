import Cocoa

// MARK: - The "+" page: a row of apps and folders to open

/// iTerm and Chrome open a new tab, a folder opens a new iTerm tab there, and any other app is opened or
/// brought forward. Choose what's here, by bundle id or folder path, with
/// `defaults write com.touchbarclaude.app launcherApps -array com.google.Chrome '~/MyProject' ...`
/// `caffeinate` is a coffee cup that keeps the Mac awake from a new iTerm tab, until you press Ctrl+C there.
/// (picked up the next time the page is opened). Whatever isn't on this Mac is left out.
final class AppsPage: NSView {
    private struct Shortcut: Equatable {
        /// The app to open it with.
        let app: URL
        /// What to hand the app so it opens a new tab, if it can.
        var tab: URL?
        /// Set for folders. Apps are recognisable by their icon alone, which leaves room for more.
        var title: String?
        var coffee = false
    }

    private static let iTerm = "com.googlecode.iterm2"
    private static let chrome = "com.google.Chrome"
    private static let defaults = [iTerm, chrome, "com.apple.dt.Xcode"]
    private let row = NSStackView()
    private var shortcuts: [Shortcut]?
    /// Called once something has been asked to open.
    var onOpen: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        row.orientation = .horizontal
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload() {
        let list = (UserDefaults.standard.stringArray(forKey: "launcherApps") ?? Self.defaults).compactMap(Self.shortcut)
        guard list != shortcuts else { return }
        shortcuts = list
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, s) in list.enumerated() { row.addArrangedSubview(button(for: s, tag: i)) }
        if list.isEmpty { row.addArrangedSubview(NSTextField(labelWithString: "Nothing to show")) }
    }

    private static func shortcut(_ entry: String) -> Shortcut? {
        let ws = NSWorkspace.shared
        if entry.hasPrefix("/") || entry.hasPrefix("~") {
            let path = (entry as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
                  let app = ws.urlForApplication(withBundleIdentifier: iTerm) else { return nil }
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            return Shortcut(app: app, tab: folder, title: folder.lastPathComponent)
        }
        if entry == "caffeinate" { return ws.urlForApplication(withBundleIdentifier: iTerm).map { Shortcut(app: $0, coffee: true) } }
        guard let app = ws.urlForApplication(withBundleIdentifier: entry) else { return nil }
        switch entry {
        case iTerm: return Shortcut(app: app, tab: FileManager.default.homeDirectoryForCurrentUser)
        case chrome: return Shortcut(app: app, tab: URL(string: "chrome://newtab/"))
        default: return Shortcut(app: app)
        }
    }

    private static var cup: NSImage {
        NSImage(size: NSSize(width: 22, height: 22), flipped: false) { r in
            let s = NSAttributedString(string: "☕️", attributes: [.font: NSFont.systemFont(ofSize: 18)]), z = s.size()
            s.draw(at: NSPoint(x: r.midX - z.width / 2, y: r.midY - z.height / 2))
            return true
        }
    }

    /// With no title set, iTerm shows the running command's name, so running it as "☕️" makes that the whole title.
    /// The trap lets Ctrl+C end only caffeinate, leaving a normal shell.
    static let stayAwake = #"printf '\e]0;\a'; echo '☕️ Keeping this Mac awake. Press Ctrl+C to stop.'; trap : INT; (trap - INT; exec -a ☕️ caffeinate); trap - INT"#

    private func button(for s: Shortcut, tag: Int) -> NSButton {
        let icon = s.coffee ? Self.cup : NSWorkspace.shared.icon(forFile: s.app.path)
        icon.size = NSSize(width: 22, height: 22)
        let b = ShortcutButton(title: s.title ?? "", image: icon, target: self, action: #selector(open(_:)))
        b.tag = tag
        b.imagePosition = s.title == nil ? .imageOnly : .imageLeading
        b.imageHugsTitle = true
        if s.title == nil { b.widthAnchor.constraint(equalToConstant: 40).isActive = true }   // 72 by default
        b.setAccessibilityLabel(s.coffee ? "Keep awake" : s.title ?? s.app.deletingPathExtension().lastPathComponent)
        return b
    }

    @objc private func open(_ sender: NSButton) {
        guard let s = shortcuts?[sender.tag] else { return }
        let config = NSWorkspace.OpenConfiguration()
        if s.coffee {
            SpokenCommands.openTab(in: NSHomeDirectory(), run: Self.stayAwake, script: "caffeinate")
        } else if let tab = s.tab {
            NSWorkspace.shared.open([tab], withApplicationAt: s.app, configuration: config)
        } else {
            NSWorkspace.shared.openApplication(at: s.app, configuration: config)
        }
        onOpen?()
    }
}

private final class ShortcutButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }   // clickable in the island
}
