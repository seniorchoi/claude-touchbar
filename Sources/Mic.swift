import Cocoa

// MARK: - The mic button: hold to talk to Claude Code

/// Claude Code's own dictation starts when Space is held in its prompt, and ends when it's let go. Holding this
/// button holds Space, so it's the same speech to text. With `"autoSubmit": true` under `voice` in
/// ~/.claude/settings.json, Claude Code also sends what you said (three words or more) when you let go.
final class PushToTalk {
    private static let space: CGKeyCode = 49
    private var timer: Timer?
    private var target: NSRunningApplication?
    private var pressedAt = 0.0
    private var keyDown = false

    func begin(in app: NSRunningApplication) {
        end()
        target = app
        pressedAt = CACurrentMediaTime()
        if !isFront, let url = app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
        // Claude Code tells a held key from a tapped one by its repeats, so send them like a keyboard does.
        let t = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func end() {
        timer?.invalidate()
        timer = nil
        if keyDown { post(down: false) }
        keyDown = false
        target = nil
    }

    private var isFront: Bool {
        guard let target else { return false }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier
    }

    private func tick() {
        let held = CACurrentMediaTime() - pressedAt
        guard held > 0.15 else { return }   // a brush of the finger types nothing
        guard isFront else {
            // Still coming forward, or you switched away: never type spaces into another app.
            if keyDown || held > 2 { end() }
            return
        }
        post(down: true, isRepeat: keyDown)
        keyDown = true
    }

    private func post(down: Bool, isRepeat: Bool = false) {
        guard let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: Self.space, keyDown: down) else { return }
        e.flags = []
        e.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        e.post(tap: .cghidEventTap)
    }
}

/// Sits over the second segment of the page switcher, which can't tell when a finger goes down and up.
final class MicButton: NSView {
    /// Returns whether it's now listening.
    var onPress: (() -> Bool)?
    var onRelease: (() -> Void)?
    private var pressed = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = .direct
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Hold to talk")
    }
    required init?(coder: NSCoder) { fatalError() }

    private func press() { if !pressed { pressed = onPress?() ?? false } }
    private func release() {
        guard pressed else { return }
        pressed = false
        onRelease?()
    }

    override func touchesBegan(with event: NSEvent) { press() }
    override func touchesEnded(with event: NSEvent) { release() }
    override func touchesCancelled(with event: NSEvent) { release() }
    // In the island
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { press() }
    override func mouseUp(with event: NSEvent) { release() }

    override func draw(_ dirtyRect: NSRect) {
        let red = NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
        if pressed {
            red.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        // Recording dot: solid red at rest, white on the red button while held.
        let d: CGFloat = 16
        (pressed ? NSColor.white : red).setFill()
        NSBezierPath(ovalIn: NSRect(x: bounds.midX - d / 2, y: bounds.midY - d / 2, width: d, height: d)).fill()
    }
}

// MARK: - "Change model to Opus"

/// Claude can't change its own model or effort, so the hook holds back a prompt that only asks for that and leaves
/// the slash command in ~/.claude/claudebar/typed/<session>. This types it into the terminal you said it in.
final class SpokenCommands {
    private static let root = StatusModel.dir.deletingLastPathComponent()
    private static let inbox = root.appendingPathComponent("typed")
    /// Our pid, while we're able to type. Without it the hook lets every prompt through to Claude.
    private static let ready = root.appendingPathComponent("can-type")
    private var lastLook = 0.0, lastReady = -1e9

    /// A new iTerm tab in `folder` running Claude Code. A script does it rather than typing, so nothing can land in
    /// the tab you're in. When Claude quits, the tab stays as a normal shell.
    static func openTab(in folder: String, run: String = "claude", script name: String = "new-session") {
        guard let iTerm = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.googlecode.iterm2") else { NSSound.beep(); return }
        let quoted = "'" + folder.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let script = root.appendingPathComponent(name + ".command")
        do {
            try "#!/bin/zsh -il\ncd -- \(quoted) || exit\n\(run)\nexec zsh -il\n".write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        } catch { NSSound.beep(); return }
        NSWorkspace.shared.open([script], withApplicationAt: iTerm, configuration: NSWorkspace.OpenConfiguration())
    }

    func tick(host: (String) -> NSRunningApplication?) {
        let now = CACurrentMediaTime()
        if now - lastReady > 3 {
            lastReady = now
            if KeyTyper.allowed {
                try? "\(getpid())".write(to: Self.ready, atomically: true, encoding: .utf8)
            } else {
                try? FileManager.default.removeItem(at: Self.ready)
            }
        }
        guard now - lastLook > 0.15 else { return }
        lastLook = now
        for url in (try? FileManager.default.contentsOfDirectory(at: Self.inbox, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let written = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let command = (try? String(contentsOf: url, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            try? FileManager.default.removeItem(at: url)
            if written.timeIntervalSinceNow > -5, command.hasPrefix("open /") {
                Self.openTab(in: String(command.dropFirst(5)))
                continue
            }
            guard written.timeIntervalSinceNow > -5, command.hasPrefix("/"), KeyTyper.allowed,
                  let app = host(url.lastPathComponent) else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {   // let Claude Code show that it held the prompt back
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return }
                KeyTyper.clearLine()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { KeyTyper.type(command, pressReturn: true) {} }
            }
        }
    }
}

extension KeyTyper {
    /// Ctrl+U: clears what's in the prompt.
    static func clearLine() {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: 32, keyDown: down) else { continue }
            e.flags = .maskControl
            e.post(tap: .cghidEventTap)
        }
    }
}
