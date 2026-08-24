import AppKit
import Foundation

// MARK: - Domain

/// Aggregate light color, in ascending order of "needs your attention".
enum Light {
    case none      // no live sessions — dot hidden
    case green     // everything working
    case yellow    // a session is blocked on your approval
    case red       // a session finished and is waiting for you

    var color: NSColor {
        switch self {
        case .none:   return NSColor(white: 0.55, alpha: 0.6)
        case .green:  return NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1) // #34C759
        case .yellow: return NSColor(srgbRed: 1.00, green: 0.62, blue: 0.04, alpha: 1) // #FF9F0A
        case .red:    return NSColor(srgbRed: 1.00, green: 0.23, blue: 0.19, alpha: 1) // #FF3B30
        }
    }

    var shouldPulse: Bool { self == .red || self == .yellow }
}

/// One tracked Claude Code session, as written by hooks/semafor.sh.
struct Session: Decodable {
    let session_id: String
    let state: String   // "working" | "permission" | "idle"
    let cwd: String
    let pid: Int32
    let ts: Int

    var light: Light {
        switch state {
        case "working":    return .green
        case "permission": return .yellow
        case "idle":       return .red
        default:           return .none
        }
    }

    var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? "session" : name
    }
}

// MARK: - Config

/// User-tunable settings, hot-reloaded from ~/.claude/semafor.json.
struct Config: Equatable {
    var baseDotSize: Double = 26
    var greenScale: Double = 1.0
    var yellowScale: Double = 1.15
    var redScale: Double = 1.6
    var pulseSeconds: Double = 0.9        // half-cycle for yellow; full blink ≈ 2×
    var redPulseSeconds: Double = 1.6     // slower blink for red

    static let path = (NSHomeDirectory() as NSString)
        .appendingPathComponent(".claude/semafor.json")

    func scale(for light: Light) -> Double {
        switch light {
        case .red:    return redScale
        case .yellow: return yellowScale
        default:      return greenScale
        }
    }

    func pulseSeconds(for light: Light) -> Double {
        light == .red ? redPulseSeconds : pulseSeconds
    }

    var maxScale: Double { max(1.0, max(greenScale, max(yellowScale, redScale))) }
    var maxDotSize: CGFloat { CGFloat(baseDotSize * maxScale) }

    /// Decodes from JSON, keeping defaults for any missing/invalid field.
    static func load(from data: Data) -> Config {
        struct Raw: Decodable {
            var baseDotSize: Double?
            var greenScale: Double?
            var yellowScale: Double?
            var redScale: Double?
            var pulseSeconds: Double?
            var redPulseSeconds: Double?
        }
        var c = Config()
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return c }
        if let v = raw.baseDotSize, v > 0 { c.baseDotSize = v }
        if let v = raw.greenScale, v > 0 { c.greenScale = v }
        if let v = raw.yellowScale, v > 0 { c.yellowScale = v }
        if let v = raw.redScale, v > 0 { c.redScale = v }
        if let v = raw.pulseSeconds, v > 0 { c.pulseSeconds = v }
        if let v = raw.redPulseSeconds, v > 0 { c.redPulseSeconds = v }
        return c
    }

    /// Writes a default config file if none exists, so there's something to edit.
    static func writeDefaultIfMissing() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: path) else { return }
        let def = Config()
        let dict: [String: Double] = [
            "baseDotSize": def.baseDotSize,
            "greenScale": def.greenScale,
            "yellowScale": def.yellowScale,
            "redScale": def.redScale,
            "pulseSeconds": def.pulseSeconds,
            "redPulseSeconds": def.redPulseSeconds,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: dict,
                                                  options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}

// MARK: - State store

/// Reads session state files from /tmp/semafor and reaps dead sessions.
enum StateStore {
    static let dir = "/tmp/semafor"

    static func read() -> [Session] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }

        var sessions: [Session] = []
        for name in names where name.hasSuffix(".json") && !name.hasPrefix(".") {
            let path = (dir as NSString).appendingPathComponent(name)
            guard let data = fm.contents(atPath: path),
                  let s = try? JSONDecoder().decode(Session.self, from: data)
            else { continue }

            if s.pid > 0 && !processIsAlive(s.pid) && s.light == .green {
                try? fm.removeItem(atPath: path)
                continue
            }
            sessions.append(s)
        }

        let rank: (Light) -> Int = { l in
            switch l { case .red: return 0; case .yellow: return 1; case .green: return 2; case .none: return 3 }
        }
        return sessions.sorted { rank($0.light) < rank($1.light) }
    }

    static func clearAll() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return }
        for name in names where name.hasSuffix(".json") {
            try? fm.removeItem(atPath: (dir as NSString).appendingPathComponent(name))
        }
    }

    private static func processIsAlive(_ pid: Int32) -> Bool {
        if kill(pid, 0) == 0 { return true }
        return errno != ESRCH
    }
}

// MARK: - Overlay dot view

final class DotView: NSView {
    var color: NSColor = Light.none.color { didSet { needsDisplay = true } }
    /// Diameter of the drawn circle; the view itself is sized to the largest possible dot.
    var diameter: CGFloat = 26 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let d = min(diameter, min(bounds.width, bounds.height) - 3)
        let r = NSRect(x: (bounds.width - d) / 2, y: (bounds.height - d) / 2, width: d, height: d)

        let ring = NSBezierPath(ovalIn: r.insetBy(dx: -1.5, dy: -1.5))
        NSColor(white: 0, alpha: 0.35).setStroke()
        ring.lineWidth = 2
        ring.stroke()

        color.setFill()
        NSBezierPath(ovalIn: r).fill()

        let hl = NSRect(x: r.minX + r.width * 0.24, y: r.midY,
                        width: r.width * 0.52, height: r.height * 0.34)
        NSColor(white: 1, alpha: 0.28).setFill()
        NSBezierPath(ovalIn: hl).fill()
    }
}

// MARK: - Positioning

enum Corner: String, CaseIterable {
    case topRight, topLeft, bottomRight, bottomLeft
    var title: String {
        switch self {
        case .topRight:    return "Top Right"
        case .topLeft:     return "Top Left"
        case .bottomRight: return "Bottom Right"
        case .bottomLeft:  return "Bottom Left"
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let margin: CGFloat = 14

    private var window: NSPanel!
    private var dotView: DotView!
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    private var config = Config()
    private var configMtime: Date?
    private var currentPulsePeriod: Double?

    // Debounce state for the "green hold": what we're currently showing, and
    // when green first became eligible.
    // Snooze: user has silenced the current alert. Stays hidden while anything
    // needs attention; automatically wakes (and shows green) the moment Claude
    // is working again — i.e. the aggregate is no longer red/yellow.
    private var isSnoozed = false

    private let defaults = UserDefaults.standard
    private var corner: Corner {
        get { Corner(rawValue: defaults.string(forKey: "corner") ?? "") ?? .topRight }
        set { defaults.set(newValue.rawValue, forKey: "corner"); positionWindow() }
    }
    private var overlayHidden: Bool {
        get { defaults.bool(forKey: "overlayHidden") }
        set { defaults.set(newValue, forKey: "overlayHidden") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Config.writeDefaultIfMissing()
        reloadConfigIfChanged()
        setupOverlay()
        setupStatusItem()
        tick()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in self?.positionWindow()
        }
    }

    // MARK: Config

    /// Returns true if the config changed (and applies it).
    @discardableResult
    private func reloadConfigIfChanged() -> Bool {
        let attrs = try? FileManager.default.attributesOfItem(atPath: Config.path)
        let mtime = attrs?[.modificationDate] as? Date
        if let mtime, mtime == configMtime { return false }
        configMtime = mtime
        if let data = FileManager.default.contents(atPath: Config.path) {
            let newConfig = Config.load(from: data)
            let changed = newConfig != config
            config = newConfig
            return changed
        }
        return false
    }

    // MARK: Overlay window

    private func setupOverlay() {
        let side = config.maxDotSize
        let rect = NSRect(x: 0, y: 0, width: side, height: side)
        let panel = NSPanel(contentRect: rect,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true

        let view = DotView(frame: rect)
        view.wantsLayer = true
        panel.contentView = view

        self.window = panel
        self.dotView = view
        applyWindowSize()
        positionWindow()
    }

    private func applyWindowSize() {
        let side = config.maxDotSize
        var frame = window.frame
        frame.size = NSSize(width: side, height: side)
        window.setFrame(frame, display: true)
        dotView.frame = NSRect(x: 0, y: 0, width: side, height: side)
    }

    private func positionWindow() {
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let side = config.maxDotSize
        let x: CGFloat, y: CGFloat
        switch corner {
        case .topRight:    x = vf.maxX - side - margin; y = vf.maxY - side - margin
        case .topLeft:     x = vf.minX + margin;        y = vf.maxY - side - margin
        case .bottomRight: x = vf.maxX - side - margin; y = vf.minY + margin
        case .bottomLeft:  x = vf.minX + margin;        y = vf.minY + margin
        }
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func applyPulse(_ light: Light, pulse: Bool) {
        guard let layer = dotView.layer else { return }
        guard pulse && light.shouldPulse else {
            layer.removeAnimation(forKey: "pulse")
            layer.opacity = 1.0
            currentPulsePeriod = nil
            return
        }
        let period = config.pulseSeconds(for: light)
        if currentPulsePeriod == period && layer.animation(forKey: "pulse") != nil { return }
        layer.removeAnimation(forKey: "pulse")
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1.0
        a.toValue = 0.3
        a.duration = period
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(a, forKey: "pulse")
        currentPulsePeriod = period
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = dotImage(Light.none.color, diameter: 13)
        statusItem.button?.imagePosition = .imageLeading
    }

    private func dotImage(_ color: NSColor, diameter: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: diameter, height: diameter))
        img.lockFocus()
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: diameter - 2, height: diameter - 2)).fill()
        img.unlockFocus()
        img.isTemplate = false
        return img
    }

    private func coloredDotAttr(_ light: Light) -> NSAttributedString {
        NSAttributedString(string: "\u{25CF} ", attributes: [.foregroundColor: light.color])
    }

    private func buildMenu(_ entries: [(session: Session, light: Light)]) {
        let menu = NSMenu()
        let header = NSMenuItem(title: entries.isEmpty
                                ? "Semafor — no active sessions"
                                : "Semafor — \(entries.count) session\(entries.count == 1 ? "" : "s")",
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        // Snooze — only meaningful while something needs your attention.
        let hasAttention = entries.contains { $0.light == .red || $0.light == .yellow }
        if hasAttention {
            let item = NSMenuItem(title: isSnoozed ? "Wake up now" : "Snooze until Claude works again",
                                  action: isSnoozed ? #selector(wake) : #selector(snooze),
                                  keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            menu.addItem(.separator())
        }

        let labelFor: (Light) -> String = { l in
            switch l {
            case .green:  return "working"
            case .yellow: return "needs approval"
            case .red:    return "waiting for you"
            case .none:   return ""
            }
        }
        for e in entries {
            let line = NSMutableAttributedString(attributedString: coloredDotAttr(e.light))
            line.append(NSAttributedString(string: "\(e.session.project)  —  \(labelFor(e.light))"))
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.attributedTitle = line
            item.isEnabled = false
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let repositionItem = NSMenuItem(title: "Reposition", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for c in Corner.allCases {
            let mi = NSMenuItem(title: c.title, action: #selector(selectCorner(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = c.rawValue
            mi.state = (c == corner) ? .on : .off
            sub.addItem(mi)
        }
        repositionItem.submenu = sub
        menu.addItem(repositionItem)

        let hideItem = NSMenuItem(title: "Hide overlay dot", action: #selector(toggleOverlay), keyEquivalent: "")
        hideItem.target = self
        hideItem.state = overlayHidden ? .on : .off
        menu.addItem(hideItem)

        let configItem = NSMenuItem(title: "Edit settings…", action: #selector(openConfig), keyEquivalent: "")
        configItem.target = self
        menu.addItem(configItem)

        let clearItem = NSMenuItem(title: "Clear all sessions", action: #selector(clearAll), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Semafor", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    // MARK: Tick

    private func tick() {
        if reloadConfigIfChanged() {
            applyWindowSize()
            positionWindow()
            currentPulsePeriod = nil      // force pulse rebuild with new periods
        }

        let sessions = StateStore.read()

        let rank: (Light) -> Int = { l in
            switch l { case .red: return 0; case .yellow: return 1; case .green: return 2; case .none: return 3 }
        }
        let entries = sessions
            .map { (session: $0, light: $0.light) }
            .sorted { rank($0.light) < rank($1.light) }

        let agg: Light = {
            let lights = entries.map { $0.light }
            if lights.contains(.red)    { return .red }
            if lights.contains(.yellow) { return .yellow }
            if lights.contains(.green)  { return .green }
            return .none
        }()

        let shown = agg
        let attention = entries.filter { $0.light == .red || $0.light == .yellow }

        // Snooze hides the overlay while something needs you, and lifts itself
        // the moment Claude is working again (aggregate green) or all sessions
        // are gone — so the green light comes on and normal operation resumes.
        if !shown.shouldPulse { isSnoozed = false }
        let doPulse = shown.shouldPulse && !isSnoozed

        dotView.color = shown.color
        dotView.diameter = CGFloat(config.baseDotSize * config.scale(for: shown))

        let showDot = shown != .none && !overlayHidden && !isSnoozed
        if showDot {
            if !window.isVisible { window.orderFrontRegardless() }
            applyPulse(shown, pulse: doPulse)
        } else {
            if window.isVisible { window.orderOut(nil) }
            applyPulse(.none, pulse: false)
        }

        statusItem.button?.image = dotImage(shown.color, diameter: 13)
        statusItem.button?.title = attention.isEmpty ? "" : " \(attention.count)"

        buildMenu(entries)
    }

    // MARK: Actions

    @objc private func selectCorner(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let c = Corner(rawValue: raw) else { return }
        corner = c
        tick()
    }

    @objc private func toggleOverlay() { overlayHidden.toggle(); tick() }

    @objc private func snooze() { isSnoozed = true; tick() }

    @objc private func wake() { isSnoozed = false; tick() }

    @objc private func openConfig() {
        Config.writeDefaultIfMissing()
        NSWorkspace.shared.open(URL(fileURLWithPath: Config.path))
    }

    @objc private func clearAll() {
        StateStore.clearAll()
        isSnoozed = false
        tick()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

// MARK: - Bootstrap

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
