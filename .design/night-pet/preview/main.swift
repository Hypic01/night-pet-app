// Night pet preview: the picked cat (DESIGN.md D1, D2, D5 four-legged body) lives on the bottom of the screen (D3),
// with user-picked coat and pattern (D4) and play interactions. Prototype only.
import AppKit
import SwiftUI
import ServiceManagement

// macOS reports the Dock's rectangle through this CoreDock call (private; fine for this preview).
// A shipped app would read the Dock's frame through the Accessibility API instead.
private typealias DockRectFn = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void
private let coreDockGetRect: DockRectFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockGetRect").map { unsafeBitCast($0, to: DockRectFn.self) }

let onboardingTestScenario = ProcessInfo.processInfo.environment["NIGHTPET_ONBOARDTEST"]
private let menuTest = ProcessInfo.processInfo.environment["NIGHTPET_MENUTEST"] == "1"
private let ignoreFullScreen = ProcessInfo.processInfo.environment["NIGHTPET_IGNORE_FULLSCREEN"] == "1"

let coats = ["orange", "cream", "white", "gray", "blue", "black", "chocolate", "mint", "lavender", "pink"]
let patterns = ["socks", "solid", "tuxedo", "tabby"]
let frameKeys = ["breathe", "walk1", "walk2", "blink", "sleep", "sleep2", "happy", "held", "dizzy", "squash", "yawn", "pethead", "purr", "icon", "iconsleep"]
let catFolder = "cat2"

func asset(_ name: String) -> NSImage? {
    NSImage(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("assets/\(name).png"))
}
/// Draws a sprite with hard pixel edges at any size.
func crisp(_ src: NSImage, height: CGFloat) -> NSImage {
    let w = src.size.width * height / src.size.height
    return NSImage(size: NSSize(width: w, height: height), flipped: false) { r in
        NSGraphicsContext.current?.imageInterpolation = .none; src.draw(in: r); return true
    }
}
func rgb(_ h: Int) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

// Little pixel emotes that float above the cat.
enum Emote { case heart, star, dots, bang, question, z }
let emoteArt: [Emote: ([String], NSColor)] = [
    .heart: ([".#.#.", "#####", "#####", ".###.", "..#.."], rgb(0xFF6F91)),
    .star: ([".#.", "###", ".#."], rgb(0xFFD86B)),
    .dots: (["#.#.#"], rgb(0xD8D2C6)),
    .bang: (["#", "#", "#", ".", "#"], rgb(0xFFFFFF)),
    .question: (["###", "..#", ".##", "...", ".#."], rgb(0xFFFFFF)),
    .z: (["###", "..#", ".#.", "#..", "###"], rgb(0xA8A2B4)),
]
struct Particle { var kind: Emote; var x: CGFloat; var y: CGFloat; var vx: CGFloat; var vy: CGFloat; var age = 0.0; var life: Double }

final class PetView: NSView {
    var frames: [String: NSImage] = [:]; var frameKey = "idle"
    var scale: CGFloat = 6; var mirrored = false
    var lift: CGFloat = 0     // sprite px (breathing, steps)
    var jump: CGFloat = 0     // points (hop when clicked)
    var shiftX: CGFloat = 0   // sprite px (wobble, sway)
    var particles: [Particle] = []
    var onDragStart: (() -> Void)?; var onDrag: ((CGFloat, CGFloat, Double) -> Void)?; var onUp: ((Bool) -> Void)?
    var onStroke: ((CGPoint, CGFloat) -> Void)?   // where on the cat (sprite px, art facing right) and how far the cursor moved
    var onboardingStretch: CGFloat = 1
    var onboardingImpact: Double?
    fileprivate static let onboardingPuffCount = 8
    var catRect = NSRect.zero; private var lastHover: NSPoint?; private var hoverSince = Date()
    private var last = NSPoint.zero; private var lastT = 0.0; private var dragged = false
    override var isFlipped: Bool { false }
    var footprint: NSSize { frames["idle"]?.size ?? NSSize(width: 23, height: 19) }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .none
        guard let img = frames[frameKey] ?? frames["idle"] else { return }
        let w = img.size.width * scale, h = img.size.height * scale
        let rect = NSRect(x: ((bounds.width - w) / 2 + shiftX * scale).rounded(), y: lift * scale + jump.rounded(), width: w, height: h)
        catRect = rect
        if mirrored || onboardingStretch != 1 {
            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform()
            t.translateX(by: rect.midX, yBy: rect.minY)
            t.scaleX(by: (mirrored ? -1 : 1) / onboardingStretch, yBy: onboardingStretch)
            t.translateX(by: -rect.midX, yBy: -rect.minY)
            t.concat()
            img.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        } else { img.draw(in: rect) }
        if let progress = onboardingImpact {
            let g = FirstLaunchGeometry.self
            let expansion = 1 + progress
            let ring = CGRect(x: rect.midX - g.ring.width * expansion / 2, y: 0,
                              width: g.ring.width * expansion, height: g.ring.height * expansion)
            NSColor(PetTokens.primary).withAlphaComponent(1 - progress).setStroke()
            let outline = NSBezierPath(rect: ring)
            outline.lineWidth = PetTokens.controlBorder
            outline.stroke()
            NSColor(PetTokens.onSurface).withAlphaComponent(1 - progress).setFill()
            for index in 0..<Self.onboardingPuffCount {
                let direction: CGFloat = index < 4 ? -1 : 1
                let lane = CGFloat(index % 4 + 1)
                let x = rect.midX + direction * (g.ring.width / 2 + lane * g.puff * expansion)
                let y = g.puff * (1 + (5 - lane) * sin(progress * .pi))
                CGRect(x: x.rounded(), y: y.rounded(), width: g.puff, height: g.puff).fill()
            }
        }
        let originX = (bounds.width - footprint.width * scale) / 2
        for p in particles {
            guard let (art, color) = emoteArt[p.kind] else { continue }
            let fade = p.age > p.life - 0.3 ? max(0, (p.life - p.age) / 0.3) : 1
            color.withAlphaComponent(fade).setFill()
            let c = max(2, (scale * (p.kind == .heart || p.kind == .question || p.kind == .bang ? 0.8 : 0.6)).rounded())
            let artW = CGFloat(art[0].count) * c
            let ox = (mirrored ? originX + footprint.width * scale - p.x * scale - artW : originX + p.x * scale).rounded(), oy = (p.y * scale).rounded()
            for (row, line) in art.enumerated() {
                for (col, ch) in line.enumerated() where ch == "#" {
                    NSRect(x: ox + CGFloat(col) * c, y: oy + CGFloat(art.count - 1 - row) * c, width: c, height: c).fill()
                }
            }
        }
    }
    override func mouseDown(with e: NSEvent) { last = NSEvent.mouseLocation; lastT = e.timestamp; dragged = false }
    override func mouseDragged(with e: NSEvent) {
        guard let win = window else { return }
        let now = NSEvent.mouseLocation, dx = now.x - last.x, dy = now.y - last.y
        if !dragged { dragged = true; onDragStart?() }
        win.setFrameOrigin(NSPoint(x: win.frame.origin.x + dx, y: win.frame.origin.y + dy))
        onDrag?(dx, dy, max(0.001, e.timestamp - lastT))
        last = now; lastT = e.timestamp
    }
    override func mouseUp(with e: NSEvent) { onUp?(dragged) }

    // The cursor is a hand: moving it over the cat strokes it.
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseExited(with e: NSEvent) { lastHover = nil }
    override func mouseMoved(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        guard catRect.insetBy(dx: scale, dy: 0).contains(p) else { lastHover = nil; return }
        if lastHover == nil { hoverSince = Date() }
        let d = lastHover.map { hypot(p.x - $0.x, p.y - $0.y) } ?? 0; lastHover = p
        guard Date().timeIntervalSince(hoverSince) > 0.3 else { return }   // just passing by is not petting
        var sx = (p.x - catRect.minX) / scale; if mirrored { sx = catRect.width / scale - sx }
        onStroke?(CGPoint(x: sx, y: (p.y - catRect.minY) / scale), d)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!; var panel: NSPanel!; var view: PetView!
    lazy var menuPopover = MenuPopover(app: self)
    let store: UserDefaults = {
        let suite: String
        if menuTest { suite = "me.joon.nightpetpreview.menutest" }
        else if onboardingTestScenario != nil { suite = "me.joon.nightpetpreview.onboardtest" }
        else { return .standard }
        guard let defaults = UserDefaults(suiteName: suite) else {
            fatalError("Could not open the test settings suite \(suite)")
        }
        defaults.removePersistentDomain(forName: suite)
        if menuTest {
            defaults.set(true, forKey: "firstLaunchDone")
            defaults.set("Pudding", forKey: "name")
            defaults.set("orange", forKey: "coat")
            defaults.set("socks", forKey: "pattern")
            defaults.set(PetSize.medium.rawValue, forKey: "deskSize")
        }
        return defaults
    }()
    private var testLogin: Bool?
    var coat = "orange", pattern = "socks"
    var deskHeight = PetSize.medium.deskHeight
    var wander = true, boredAfter = 30.0

    enum Mode { case idle, walk, nap, held, fall, react, petting }
    var mode = Mode.idle, modeUntil = Date().addingTimeInterval(2)
    var targetX: CGFloat = 0, arriveEmote: Emote?
    var vx: CGFloat = 0, vy: CGFloat = 0, jumpV: CGFloat = 0
    var dragVX: CGFloat = 0, dragVY: CGFloat = 0, lastDrag = Date(), shake = 0.0
    var steps: [(String, Double)] = [], stepUntil = Date(), starClock = 0.0
    var walkPhase = 0, stepClock = 0.0, breathClock = 0.0, zClock = 0.0, inhale = false
    var nextBlink = Date().addingTimeInterval(3), blinkUntil = Date.distantPast
    var lastTouch = Date(), clicks: [Date] = []
    var timer: Timer?
    // petting
    var strokeEnergy: CGFloat = 0, petUntil = Date.distantPast, petHeartClock = 0.0, pettingHead = false
    // night: the screens going off is bedtime, waking them is morning
    var nightStart: Date?, mutedByUs = false, minNight: TimeInterval = 20 * 60
    var lastReport: NightReport?, reportPanel: NSPanel?

    var onboarding: OnboardingController?
    var onboardingDrop: OnboardingDrop?
    var greeting: NSPanel?
    var goodNightHint: NSPanel?
    var hintMovesToPeek = false
    var readingOnboardingPeek = false

    func applicationDidFinishLaunching(_ n: Notification) {
        PetTokens.registerFont()
        let args = CommandLine.arguments
        if onboardingTestScenario == nil, !menuTest, let flag = args.dropFirst().first,
           flag == "--render-onboarding" || flag == "--render-menu" {
            guard args.count == 3 else {
                fputs("Usage: NightPetPreview \(flag) <dir>\n", stderr)
                exit(2)
            }
            do {
                let directory = URL(fileURLWithPath: args[2], isDirectory: true)
                if flag == "--render-menu" { try renderMenu(to: directory) }
                else { try renderOnboarding(to: directory) }
                exit(0)
            } catch {
                fputs("\(flag) failed: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }
        if let size = store.string(forKey: "deskSize").flatMap(PetSize.init(rawValue:)) { deskHeight = size.deskHeight }
        coat = store.string(forKey: "coat") ?? coat; pattern = store.string(forKey: "pattern") ?? pattern
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = nil
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        view = PetView()
        view.onDragStart = { [weak self] in self?.grab() }
        view.onDrag = { [weak self] dx, dy, dt in self?.dragged(dx, dy, dt) }
        view.onUp = { [weak self] wasDrag in wasDrag ? self?.release() : self?.click() }
        view.onStroke = { [weak self] p, d in self?.stroke(p, d) }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(screensSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(screensWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.contentView = view; panel.acceptsMouseMovedEvents = true
        loadCat()
        if let f = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: f.maxX - panel.frame.width - 40, y: f.minY)) }
        let testing = ProcessInfo.processInfo.environment
        if menuTest {
            panel.orderFrontRegardless()
            DispatchQueue.main.async { self.menuPopover.runSelfTest() }
        } else if let scenario = onboardingTestScenario {
            onboardingSelfTest(scenario)
        } else if !store.bool(forKey: "firstLaunchDone"), testing["NIGHTPET_SELFTEST"] == nil, testing["NIGHTPET_FLOORTEST"] == nil {
            startOnboarding(forceDockAsk: false)
        } else {
            panel.orderFrontRegardless()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick(1.0 / 30) }
        RunLoop.main.add(timer!, forMode: .eventTracking)   // keep animating while dragging or in the menu
        if onboardingTestScenario == nil, !menuTest {
            if testing["NIGHTPET_SELFTEST"] != nil { selfTest() }
            if testing["NIGHTPET_FLOORTEST"] != nil { selfTest(floorOnly: true) }
        }
    }

    @objc private func statusItemClicked() {
        toggleMenu(testing: NSEvent.modifierFlags.contains(.option))
    }

    func toggleMenu(testing: Bool) {
        guard let button = item.button else { return }
        menuPopover.toggle(from: button, testing: testing)
    }

    /// Plays every interaction by code and prints what the cat does. No real mouse needed.
    func selfTest(floorOnly: Bool = false) {
        var seen: [String] = []
        func log(_ tag: String) {
            let kinds = Set(view.particles.map { "\($0.kind)" }).sorted().joined(separator: ",")
            let line = "\(tag) mode=\(mode) frame=\(view.frameKey) y=\(Int(panel.frame.minY)) floor=\(Int(house().floor)) jump=\(Int(view.jump)) emotes=[\(kinds)]"
            if seen.last != line { seen.append(line); print(line); fflush(stdout) }
        }
        let steps: [(Double, String, () -> Void)] = [
            (0.3, "drop", { self.dropFromSky() }),
            (2.0, "click", { self.click() }),
            (4.5, "click x7", { for _ in 0..<7 { self.click() } }),
            (8.5, "grab+shake+throw", {
                self.grab(); for i in 0..<30 { self.dragged(i % 2 == 0 ? 60 : -60, 40, 0.02) }
                self.panel.setFrameOrigin(NSPoint(x: self.panel.frame.minX, y: self.house().floor + 500)); self.release() }),
            (12.5, "gentle carry+drop", {
                self.grab(); for _ in 0..<10 { self.dragged(3, 2, 0.05) }
                self.panel.setFrameOrigin(NSPoint(x: self.panel.frame.minX, y: self.house().floor + 120)); self.lastDrag = .distantPast; self.release() }),
            (14.5, "make bored", { self.boredAfter = 1; self.lastTouch = .distantPast; self.modeUntil = .distantPast }),
            (17.0, "pet head", { self.settle(5...5); for _ in 0..<20 { self.stroke(CGPoint(x: 17, y: 14), 8) } }),
            (19.0, "pet back", { for _ in 0..<20 { self.stroke(CGPoint(x: 5, y: 6), 8) } }),
            (21.0, "fake 8h night", { self.screensSlept(); self.nightStart = Date().addingTimeInterval(-8 * 3600); self.screensWoke() }),
        ]
        let floorSteps: [(Double, String, () -> Void)] = [
            // the Dock jumped to the other monitor: the cat is left up in the air there
            (1.0, "dock left this monitor", { self.reportPanel?.close(); self.settle(8...8)
                let f = NSScreen.screens.last!.frame
                self.panel.setFrameOrigin(NSPoint(x: f.midX, y: f.minY + 89)) }),
            // the Dock came in under the cat: it hops up onto it
            (5.0, "dock came in under it", { self.settle(8...8)
                if let d = self.dockRect() { self.panel.setFrameOrigin(NSPoint(x: d.midX, y: d.minY)) } }),
            (9.0, "napping, dock left", { self.nap(8...8)
                let f = NSScreen.screens.last!.frame
                self.panel.setFrameOrigin(NSPoint(x: f.midX - 300, y: f.minY + 89)) }),
            // a full-screen app on the Dock's monitor: an invisible, click-through window that exactly covers it
            (13.0, "full-screen app opened", { self.settle(8...8)
                guard let d = self.dockRect(), let s = NSScreen.screens.first(where: { $0.frame.intersects(d) }) else { return }
                self.panel.setFrameOrigin(NSPoint(x: d.midX, y: d.maxY))
                let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.isOpaque = false; w.backgroundColor = .clear; w.alphaValue = 0.01; w.ignoresMouseEvents = true
                w.setFrame(s.frame, display: false); w.orderFrontRegardless(); self.testWindow = w }),
            // back to the desktop: the Dock is there again
            (17.0, "back to the desktop", { self.testWindow?.orderOut(nil); self.testWindow = nil }),
        ]
        let run = floorOnly ? floorSteps : steps + floorSteps.map { ($0.0 + 29, $0.1, $0.2) }
        for (t, name, f) in run { Timer.scheduledTimer(withTimeInterval: t, repeats: false) { _ in f(); log(">> " + name) } }
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in log("  ") }
        Timer.scheduledTimer(withTimeInterval: floorOnly ? 21 : 50, repeats: false) { _ in exit(0) }
    }

    // MARK: look
    func loadCat() {
        let name = "\(catFolder)/\(coat)-\(pattern)"
        var f: [String: NSImage] = [:]; f["idle"] = asset(name)
        for k in frameKeys { f[k] = asset("\(name)-\(k)") }
        view.frames = f
        view.scale = max(1, (deskHeight / view.footprint.height).rounded())
        let o = panel.frame.origin
        panel.setFrame(NSRect(x: o.x, y: o.y, width: (view.footprint.width + 12) * view.scale, height: (view.footprint.height + 16) * view.scale), display: true)
        updateIcon(); menuPopover.refresh(); view.needsDisplay = true
    }
    func updateIcon() {
        let key = mode == .nap ? "iconsleep" : "icon"
        if let img = view.frames[key] ?? view.frames["idle"] { item.button?.image = crisp(img, height: MenuGeometry.barIconHeight) }
    }

    // MARK: the floor is the house
    func screen() -> NSScreen { NSScreen.screens.first { $0.frame.contains(NSPoint(x: panel.frame.midX, y: panel.frame.midY)) } ?? NSScreen.main! }
    // The Dock is furniture. The cat stands on top of it where it is, and on the real bottom of the screen
    // everywhere else (beside a short Dock, or on the monitor the Dock just left).
    // The Dock's rectangle comes live from the Dock itself, so it is right even right after the Dock jumps monitors.
    func house() -> (minX: CGFloat, maxX: CGFloat, floor: CGFloat, top: CGFloat) {
        let s = screen(), f = s.frame, v = s.visibleFrame
        var floor = f.minY
        if store.string(forKey: "dockMode") != "edge", !hasFullScreenWindow(s), let d = dockRect(), d.width > d.height, d.intersects(f), d.minY <= f.minY + 1, (d.minX...d.maxX).contains(panel.frame.midX) { floor = d.maxY }
        return (f.minX, max(f.minX, f.maxX - panel.frame.width), floor, v.maxY - panel.frame.height)
    }
    var dockCache: (at: Date, rect: NSRect?) = (.distantPast, nil)
    // A full-screen app hides the Dock, so on that monitor the cat steps down to the real bottom.
    // When you go back to the desktop, the Dock is there again and it hops back up.
    // Seen through window bounds only (a window that exactly covers the monitor), which needs no permission.
    var fullCache: (at: Date, rects: [CGRect]) = (.distantPast, [])
    func hasFullScreenWindow(_ s: NSScreen) -> Bool {
        if ignoreFullScreen { return false }
        if Date().timeIntervalSince(fullCache.at) > 0.4 {
            let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let rects = l.compactMap { w -> CGRect? in
                guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                      let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
                return r
            }
            fullCache = (Date(), rects)
        }
        guard let primary = NSScreen.screens.first else { return false }
        let f = s.frame, cg = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
        return fullCache.rects.contains { $0.equalTo(cg) }
    }
    func dockRect() -> NSRect? {   // Cocoa screen coordinates (origin bottom left); asks the Dock at most once per frame
        if Date().timeIntervalSince(dockCache.at) < 0.03 { return dockCache.rect }
        dockCache = (Date(), readDock()); return dockCache.rect
    }
    func readDock() -> NSRect? {
        guard let get = coreDockGetRect, let primary = NSScreen.screens.first else { return nil }
        var r = CGRect.zero; get(&r)
        guard r.width > 0, r.height > 0 else { return nil }
        return NSRect(x: r.minX, y: primary.frame.maxY - r.maxY, width: r.width, height: r.height)
    }
    // logs each change of ground to ~/Library/Logs/NightPetPreview.log, so a real Dock move can be checked afterwards
    var lastGround = ""
    var testWindow: NSWindow?
    func logGround(_ floor: CGFloat) {
        let s = screen()   // what macOS's own visibleFrame says too, to see if it lags behind a Dock move
        let line = "screen=\(s.localizedName) dock=\(dockRect().map { "\(Int($0.minX))..\(Int($0.maxX)) y\(Int($0.minY)) h\(Int($0.height))" } ?? "none") visibleMinY=\(Int(s.visibleFrame.minY)) fullScreen=\(hasFullScreenWindow(s)) floor=\(Int(floor))"
        guard line != lastGround else { return }
        lastGround = line
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NightPetPreview.log")
        let entry = "\(ISO8601DateFormatter().string(from: Date())) \(line) catX=\(Int(panel.frame.midX)) y=\(Int(panel.frame.minY)) mode=\(mode)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(entry.data(using: .utf8)!); try? h.close() }
        else { try? entry.write(to: url, atomically: true, encoding: .utf8) }
    }

    // MARK: things it can do
    func emote(_ k: Emote, x: CGFloat? = nil) {
        let fw = view.footprint.width, top = view.footprint.height, headX = fw * 0.66
        switch k {
        case .heart: view.particles.append(Particle(kind: k, x: x ?? headX - 2 + .random(in: -3...3), y: top, vx: .random(in: -2...2), vy: 9, life: 1.2))
        case .star: view.particles.append(Particle(kind: k, x: .random(in: 0...(fw - 2)), y: top - 4 + .random(in: 0...4), vx: 0, vy: 3, life: 0.6))
        case .dots: view.particles.append(Particle(kind: k, x: headX - 2, y: top + 2, vx: 0, vy: 1, life: 1.8))
        case .bang: view.particles.append(Particle(kind: k, x: fw - 4, y: top + 1, vx: 0, vy: 2, life: 0.8))
        case .question: view.particles.append(Particle(kind: k, x: fw - 5, y: top + 1, vx: 0, vy: 1, life: 1.8))
        case .z: view.particles.append(Particle(kind: k, x: fw - 5, y: top - 2, vx: 2, vy: 4, life: 2.2))
        }
    }
    func settle(_ secs: ClosedRange<Double>) {
        mode = .idle; modeUntil = Date().addingTimeInterval(.random(in: secs))
        view.frameKey = "idle"; view.lift = 0; view.shiftX = 0; updateIcon()
    }
    func nap(_ secs: ClosedRange<Double>) {
        mode = .nap; modeUntil = Date().addingTimeInterval(.random(in: secs)); view.frameKey = "sleep"; zClock = 1; updateIcon()
    }
    func walk(to x: CGFloat, then e: Emote? = nil) {
        let h = house(); targetX = min(max(x, h.minX), h.maxX); arriveEmote = e
        mode = .walk; view.frameKey = "idle"; view.lift = 0
    }
    func play(_ s: [(String, Double)]) { mode = .react; steps = s; startStep() }
    func startStep() {
        guard let (k, d) = steps.first else { settle(1...3); return }
        view.frameKey = k; stepUntil = Date().addingTimeInterval(d); starClock = 1
    }

    // MARK: daily life
    func decide() {
        let bored = Date().timeIntervalSince(lastTouch) > boredAfter
        let r = Double.random(in: 0..<1), h = house(), x = panel.frame.minX
        let cursorX = NSEvent.mouseLocation.x - panel.frame.width / 2
        if bored {   // nobody has played with it in a while
            if r < 0.3 { play([("yawn", 1.4), ("idle", 0.4)]); emote(.dots) }
            else if r < 0.6 { walk(to: cursorX, then: .question) }   // comes to find you
            else if r < 0.75 { emote(.dots); settle(3...6) }
            else { nap(15...30) }
        } else {
            if r < 0.15 { nap(8...20) }
            else if r < 0.27 { walk(to: cursorX) }
            else if r < 0.6 { walk(to: x + .random(in: -260...260)) }
            else if r < 0.8 { walk(to: .random(in: h.minX...h.maxX)) }
            else { settle(2...6) }
        }
    }

    // MARK: play
    func touched() { lastTouch = Date() }
    func click() {
        dismissGreeting()
        touched(); let now = Date()
        if mode == .react, steps.contains(where: { $0.0 == "dizzy" }) { emote(.star); return }   // let it finish spinning
        let wasNapping = mode == .nap
        clicks = clicks.filter { now.timeIntervalSince($0) < 1.5 } + [now]
        let n = clicks.count
        if wasNapping { emote(.bang) }
        for i in 0..<min(n, 4) { emote(.heart, x: view.footprint.width * 0.66 - 2 + CGFloat(i - min(n, 4) / 2) * 5) }
        jumpV = n >= 4 ? 520 : 330
        if n >= 7 { clicks = []; play([("happy", 0.5), ("dizzy", 1.8), ("idle", 0.3)]) }   // too much love
        else { play([("happy", 0.9)]) }
        updateIcon()
    }
    func grab() {
        touched(); mode = .held; shake = 0; dragVX = 0; dragVY = 0
        view.frameKey = "held"; view.lift = 0; view.jump = 0; jumpV = 0
        view.particles.removeAll { $0.kind == .z }; emote(.bang); updateIcon()
    }
    func dragged(_ dx: CGFloat, _ dy: CGFloat, _ dt: Double) {
        let ivx = dx / CGFloat(dt), ivy = dy / CGFloat(dt)
        dragVX = dragVX * 0.6 + ivx * 0.4; dragVY = dragVY * 0.6 + ivy * 0.4; lastDrag = Date()
        if hypot(dragVX, dragVY) > 1300 { shake += dt } else { shake = max(0, shake - dt * 0.4) }
        view.frameKey = shake > 0.5 ? "dizzy" : "held"
        view.shiftX = min(2, max(-2, (-dragVX / 500).rounded()))   // body lags behind your hand
    }
    func release() {
        touched(); view.shiftX = 0
        let fresh = Date().timeIntervalSince(lastDrag) < 0.08
        vx = fresh ? min(1800, max(-1800, dragVX)) : 0
        vy = fresh ? min(1600, max(-1600, dragVY)) : 0
        mode = .fall; view.frameKey = shake > 0.5 ? "dizzy" : "held"
    }
    @objc func dropFromSky() {
        let f = screen().visibleFrame
        panel.setFrameOrigin(NSPoint(x: .random(in: f.minX...(f.maxX - panel.frame.width)), y: f.maxY - panel.frame.height))
        vx = 0; vy = 0; mode = .fall; view.frameKey = "held"; emote(.bang)
    }
    func land(_ impact: CGFloat) {
        vx = 0; vy = 0
        if shake > 0.5 || impact > 1500 { play([("squash", 0.22), ("dizzy", 2.4), ("idle", 0.3)]) }
        else if impact > 450 { play([("squash", 0.16), ("idle", 0.2)]) }
        else { settle(1...3) }
        shake = 0
    }

    // MARK: petting
    func stroke(_ p: CGPoint, _ d: CGFloat) {
        guard mode != .held, mode != .fall, nightStart == nil || mode == .nap else { return }
        strokeEnergy += d
        pettingHead = p.x > view.footprint.width * 0.45 && p.y > view.footprint.height * 0.4
        guard strokeEnergy > 70 else { return }
        dismissGreeting()
        touched(); petUntil = Date().addingTimeInterval(0.9)
        if mode == .nap { petHeartClock += 0.05; if petHeartClock > 1 { petHeartClock = 0; emote(.heart) }; return }   // purrs in its sleep
        if mode != .petting { mode = .petting; petHeartClock = 0.4; view.lift = 0; view.shiftX = 0 }
    }

    // MARK: night and morning
    func run(_ path: String, _ args: [String]) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        try? p.run(); p.waitUntilExit()
    }
    @objc func goodNight() {
        mutedByUs = true
        run("/usr/bin/osascript", ["-e", "set volume with output muted"])
        run("/usr/bin/pmset", ["displaysleepnow"])
    }
    @objc func screensSlept() { if nightStart == nil { nightStart = Date() }; reportPanel?.close(); nap(1...2); modeUntil = .distantFuture; updateIcon() }
    @objc func screensWoke() {
        if mutedByUs { mutedByUs = false; run("/usr/bin/osascript", ["-e", "set volume without output muted"]) }
        guard let start = nightStart else { return }
        nightStart = nil; let end = Date()
        guard end.timeIntervalSince(start) >= minNight else { settle(1...3); updateIcon(); return }   // a short screen-off is not a night
        play([("sleep", 1.2), ("yawn", 1.6), ("happy", 0.9)]); updateIcon()
        let wokeAt = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            let r = NightReader.read(from: start, to: end)
            let wait = max(0, 3.7 - Date().timeIntervalSince(wokeAt))   // let it finish yawning first
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.morning(r, countsAsNight: true) }
        }
    }
    func morning(_ r: NightReport, countsAsNight: Bool) {
        if countsAsNight, ProcessInfo.processInfo.environment["NIGHTPET_SELFTEST"] == nil {
            store.set(store.integer(forKey: "nights") + 1, forKey: "nights")
            store.set(store.integer(forKey: "aiSteps") + r.actions, forKey: "aiSteps")
            store.set(max(store.double(forKey: "longestNight"), r.end.timeIntervalSince(r.start)), forKey: "longestNight")
        }
        lastReport = r; menuPopover.refresh(); showReport(r)
        if ProcessInfo.processInfo.environment["NIGHTPET_SELFTEST"] != nil {
            print("REPORT slept=\(r.slept) steps=\(r.actions) edits=\(r.edits) commits=\(r.commits) projects=\(r.projects.count)")
            for p in r.projects.prefix(8) { print("  \(p.name): \(r.detail(p))\(p.commits.first.map { " | last commit: " + $0 } ?? "")") }
        }
    }
    func showReport(_ r: NightReport) {
        reportPanel?.close()
        let icon = view.frames["icon"] ?? NSImage()
        let host = NSHostingView(rootView: MorningView(report: r, icon: icon, night: max(1, store.integer(forKey: "nights"))) { [weak self] in
            self?.reportPanel?.close(); self?.reportPanel = nil; self?.touched(); self?.click()
        })
        host.frame.size = host.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .stationary]; p.contentView = host
        let f = screen().visibleFrame, catTop = panel.frame.minY + view.footprint.height * view.scale + 12
        let x = min(max(panel.frame.midX - host.fittingSize.width / 2, f.minX + 8), f.maxX - host.fittingSize.width - 8)
        p.setFrameOrigin(NSPoint(x: x, y: min(catTop, f.maxY - host.fittingSize.height - 8)))
        p.orderFrontRegardless(); reportPanel = p
    }
    @objc func showLastReport() { if let r = lastReport { showReport(r) } }
    @objc func previewReport() {
        let end = Date(), start = end.addingTimeInterval(-8 * 3600)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = NightReader.read(from: start, to: end)
            DispatchQueue.main.async { self.morning(r, countsAsNight: false) }
        }
    }
    @objc func toggleShortNights() { minNight = minNight > 0 ? 0 : 20 * 60; menuPopover.refresh() }

    // The floor moves: the Dock follows the mouse to the other monitor, screens get rearranged or unplugged.
    // A cat standing on the ground keeps standing on it: it drops down when the floor goes away
    // (asleep or busy, it just slides there) and steps up when the floor rises under it.
    func stayOnGround() {
        // at night the screens are off and may report nothing: leave the cat alone, the first tick after wake fixes it
        guard mode != .held, mode != .fall, nightStart == nil, !NSScreen.screens.isEmpty else { return }
        let f = house().floor, o = panel.frame.origin, awake = mode == .idle || mode == .walk
        let dir: CGFloat = mode == .walk ? (targetX > o.x ? 1 : -1) : 0
        logGround(f)
        if o.y > f + 1 {   // the ground went away: step off and drop (asleep or busy: just slide down)
            if awake { vx = dir * 110; vy = 0; mode = .fall; view.frameKey = "held" }
            else { panel.setFrameOrigin(NSPoint(x: o.x, y: f)) }
        } else if o.y < f - 1 {   // the Dock is here: hop up onto it
            if awake && f - o.y > 6 { vx = dir * 90; vy = (2 * 2600 * (f - o.y + 24)).squareRoot(); mode = .fall; view.frameKey = "walk1" }
            else { panel.setFrameOrigin(NSPoint(x: o.x, y: f)) }
        }
    }

    // MARK: the clock
    func tick(_ dt: Double) {
        if onboardingDrop != nil { tickOnboardingDrop(); return }
        if onboarding != nil && !store.bool(forKey: "firstLaunchDone") { return }
        if let greeting {
            if panel.isVisible { placeGreeting(greeting) }
            else { dismissGreeting() }
        }
        let now = Date()
        view.particles = view.particles.compactMap { var p = $0; p.age += dt; p.x += p.vx * CGFloat(dt); p.y += p.vy * CGFloat(dt); return p.age < p.life ? p : nil }
        if view.jump > 0 || jumpV > 0 {
            jumpV -= 1700 * CGFloat(dt); view.jump = max(0, view.jump + jumpV * CGFloat(dt)); if view.jump == 0 { jumpV = 0 }
        }
        strokeEnergy *= CGFloat(pow(0.25, dt))
        stayOnGround()
        switch mode {
        case .petting:
            view.frameKey = pettingHead ? "pethead" : "purr"
            petHeartClock += dt; if petHeartClock > 0.7 { petHeartClock = 0; emote(.heart) }
            if now > petUntil { settle(2...5) }
        case .held: break
        case .fall:
            let h = house(); var o = panel.frame.origin
            vy -= 2600 * CGFloat(dt); o.x += vx * CGFloat(dt); o.y += vy * CGFloat(dt); vx *= CGFloat(pow(0.5, dt))
            if o.x < h.minX { o.x = h.minX; vx = -vx * 0.5 }
            if o.x > h.maxX { o.x = h.maxX; vx = -vx * 0.5 }
            if o.y > h.top { o.y = h.top; vy = min(vy, 0) }
            if vx != 0 { view.mirrored = vx < 0 }
            if o.y <= h.floor && vy <= 0 { o.y = h.floor; panel.setFrameOrigin(o); land(-vy) } else { panel.setFrameOrigin(o) }
        case .react:
            if view.frameKey == "dizzy" {
                view.shiftX = Int(now.timeIntervalSinceReferenceDate * 7) % 2 == 0 ? -1 : 1
                starClock += dt; if starClock > 0.25 { starClock = 0; emote(.star) }
            }
            if now > stepUntil { view.shiftX = 0; if !steps.isEmpty { steps.removeFirst() }; startStep() }
        case .walk:
            let o = panel.frame.origin, f = house().floor, dx = targetX - o.x
            if abs(dx) < 2 {
                settle(1.5...6)
                if let e = arriveEmote { emote(e); arriveEmote = nil }
                break
            }
            panel.setFrameOrigin(NSPoint(x: o.x + (dx > 0 ? 1 : -1) * min(abs(dx), 55 * CGFloat(dt)), y: f))
            view.mirrored = dx < 0   // art faces right; flip when heading left
            stepClock += dt
            if stepClock > 0.16 { stepClock = 0; walkPhase += 1; view.frameKey = ["idle", "walk1", "idle", "walk2"][walkPhase % 4]; view.lift = 0 }
        case .idle, .nap:
            breathClock += dt
            if breathClock > (mode == .nap ? 1.6 : 1.2) {
                breathClock = 0; inhale.toggle()
                if mode == .nap { view.frameKey = inhale ? "sleep2" : "sleep" }
                else if view.frameKey != "blink" { view.frameKey = inhale ? "breathe" : "idle" }
            }
            if mode == .nap { zClock += dt; if zClock > 1.4 { zClock = 0; emote(.z) } }
            if mode == .idle {   // blinks now and then
                if view.frameKey == "blink", now > blinkUntil { view.frameKey = inhale ? "breathe" : "idle" }
                if now > nextBlink { view.frameKey = "blink"; blinkUntil = now.addingTimeInterval(0.16); nextBlink = now.addingTimeInterval(.random(in: 2.5...6)) }
            }
            if now > modeUntil {
                if wander { decide() } else if mode == .nap { settle(4...8) } else { modeUntil = now.addingTimeInterval(4) }
                updateIcon()
            }
        }
        view.needsDisplay = true
    }

    // MARK: menu
    // The status item toggles the popover, with testing items shown on an Option-click.
    func setCoat(_ choice: String) {
        coat = choice
        store.set(coat, forKey: "coat")
        loadCat()
    }

    func setPattern(_ choice: String) {
        pattern = choice
        store.set(pattern, forKey: "pattern")
        loadCat()
    }

    func setDesk(_ size: PetSize) {
        deskHeight = size.deskHeight
        store.set(size.rawValue, forKey: "deskSize")
        loadCat()
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: house().floor))
    }

    func setPetName(_ name: String) {
        store.set(name, forKey: "name")
        onboardingDrop?.name = name
        if greeting != nil { showGreeting(name) }
        menuPopover.refresh()
    }

    @objc func toggleBored() { boredAfter = boredAfter < 60 ? 300 : 30; menuPopover.refresh() }
    @objc func toggleWander() { wander.toggle(); settle(2...4); menuPopover.refresh() }
    @objc func toggleDesk() { if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }; menuPopover.refresh() }
}

struct OnboardingDrop {
    let start: TimeInterval
    let source: CGPoint
    let target: CGPoint
    var name: String
    let reduceMotion: Bool
    let skipped: Bool
    var placed = false
    var greeted = false
}

extension AppDelegate {
    private enum OnboardingScenario: String {
        case dock, edge, skip, reduce
    }

    private func onboardingSelfTest(_ value: String) {
        guard let scenario = OnboardingScenario(rawValue: value) else {
            print("FAIL: NIGHTPET_ONBOARDTEST must be dock, edge, skip, or reduce")
            fflush(stdout)
            exit(1)
        }
        startOnboarding(forceDockAsk: scenario == .edge)
        guard let flow = onboarding else {
            print("FAIL: onboarding did not start")
            fflush(stdout)
            exit(1)
        }
        if ProcessInfo.processInfo.environment["NIGHTPET_TEST_DOCK_SCREEN"] == "1" {
            if let dock = dockRect(), let dockScreen = NSScreen.screens.first(where: { $0.frame.intersects(dock) }) {
                flow.centerTestWindow(on: dockScreen)
            } else {
                print("NOTE no dock screen")
                fflush(stdout)
            }
        }

        let actions: [OnboardingAction]
        switch scenario {
        case .dock, .reduce: actions = [.wake, .advance, .advance]
        case .edge: actions = [.wake, .advance, .advance, .notNow]
        case .skip: actions = [.skip]
        }
        for (index, action) in actions.enumerated() {
            let finishes = index == actions.count - 1
            Timer.scheduledTimer(withTimeInterval: 0.1 + Double(index) * 1.2, repeats: false) { _ in
                if finishes && (scenario == .dock || scenario == .reduce) {
                    flow.setLogin(false)
                }
                flow.send(action)
                if finishes { self.sampleOnboardingDrop(scenario, flow: flow) }
            }
        }
    }

    private func sampleOnboardingDrop(_ scenario: OnboardingScenario, flow: OnboardingController) {
        var sawGreeting = false
        var sawHeld = false
        var sawParticles = false
        var fadeAlpha: CGFloat?

        for t in [0.10, 0.25, 0.40, 0.85, 1.15, 1.60, 2.00] {
            Timer.scheduledTimer(withTimeInterval: t, repeats: false) { _ in
                let alpha = self.panel.alphaValue
                let frame = self.view.frameKey
                let puffs = self.view.onboardingImpact == nil ? 0 : PetView.onboardingPuffCount
                let particles = self.view.particles.count + puffs
                let greeting = self.greeting?.isVisible == true
                let hint = self.goodNightHint?.isVisible == true
                sawGreeting = sawGreeting || greeting
                sawHeld = sawHeld || frame == "held"
                sawParticles = sawParticles || particles > 0
                if t == 0.25 { fadeAlpha = alpha }
                let time = String(format: "%.2f", t)
                print("t=\(time) alpha=\(alpha) y=\(self.panel.frame.minY) frame=\(frame) particles=\(particles) greeting=\(greeting) hint=\(hint)")
                fflush(stdout)
            }
        }
        func reportResult(peekShown: Bool) {
            let done = self.store.bool(forKey: "firstLaunchDone")
            let dockMode = self.store.string(forKey: "dockMode") ?? "none"
            let name = self.store.string(forKey: "name") ?? ""
            let catFrame = self.panel.frame
            let y = catFrame.minY
            let dock = self.dockRect()
            let dockTop = dock?.maxY
            let dockMinX = dock.map { String(describing: $0.minX) } ?? "none"
            let dockMaxX = dock.map { String(describing: $0.maxX) } ?? "none"
            let catScreen = self.screen()
            let screenBottom = catScreen.frame.minY
            let floor = self.house().floor
            let fullScreen = self.hasFullScreenWindow(catScreen)
            let login = self.testLogin
            print("RESULT firstLaunchDone=\(done) dockMode=\(dockMode) name=\(name) y=\(y) dockTop=\(dockTop.map { String(describing: $0) } ?? "none") screenBottom=\(screenBottom) login=\(login.map { String($0) } ?? "untouched") floor=\(floor) fullScreen=\(fullScreen)"
                + " ignoreFullScreen=\(ignoreFullScreen) dockMinX=\(dockMinX) dockMaxX=\(dockMaxX) catMidX=\(catFrame.midX) catScreen=\(catScreen.localizedName)")

            var passed = true
            func expect(_ condition: Bool, _ reason: String) {
                if !condition { passed = false }
                print(condition ? "PASS" : "FAIL: \(reason)")
            }
            expect(done, "first launch did not complete")
            expect(!name.isEmpty, "the cat has no name")
            if scenario != .skip {
                expect(peekShown, "the peek did not show")
            }
            if scenario == .dock || scenario == .reduce {
                expect(abs(y - floor) <= 1, "the cat did not land on the floor")
                if !fullScreen, let dockTop {
                    expect(abs(y - dockTop) <= 1, "the cat did not land on the Dock")
                }
            }
            switch scenario {
            case .dock:
                expect(login == false, "login was not set to false")
                expect(sawGreeting, "the greeting did not show")
            case .edge:
                expect(dockMode == "edge", "dockMode is not edge")
                expect(abs(y - screenBottom) <= 1, "the cat did not land at the bottom of the screen")
                expect(login == true, "login was not set to true")
            case .skip:
                expect(login == nil, "Skip changed the login setting")
                expect(!peekShown, "Skip showed the peek")
            case .reduce:
                expect(!sawHeld, "Reduce Motion showed the held frame")
                expect(!sawParticles, "Reduce Motion showed particles")
                expect(fadeAlpha.map { $0 < 1 } ?? false, "alpha at 0.25 s was not below 1")
            }
            fflush(stdout)
            exit(passed ? 0 : 1)
        }

        Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { _ in
            self.dismissGoodNightHint()
            let dismissedAt = ProcessInfo.processInfo.systemUptime
            let timeout: TimeInterval = scenario == .skip ? 3 : 15
            var sawPeek = flow.isPeekVisible
            Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { timer in
                let elapsed = ProcessInfo.processInfo.systemUptime - dismissedAt
                sawPeek = sawPeek || flow.isPeekVisible
                guard elapsed >= timeout || (scenario != .skip && sawPeek) else { return }
                timer.invalidate()
                let seconds = String(format: "%.2f", elapsed)
                print("PEEK shown=\(sawPeek) after=\(seconds)")
                reportResult(peekShown: sawPeek)
            }
        }
    }

    func startOnboarding(forceDockAsk: Bool) {
        onboarding?.dismiss()
        onboardingDrop = nil
        view.onboardingStretch = 1
        view.onboardingImpact = nil
        view.particles.removeAll()
        view.jump = 0
        jumpV = 0
        dismissGreeting()
        hintMovesToPeek = false
        readingOnboardingPeek = false
        dismissGoodNightHint()
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        panel.orderOut(nil)
        reportPanel?.close()

        let flow = OnboardingController()
        onboarding = flow
        flow.onCatChange = { [weak self] cat in
            guard let self else { return }
            self.coat = cat.coat
            self.pattern = cat.pattern
            self.deskHeight = cat.size.deskHeight
            self.store.set(cat.coat, forKey: "coat")
            self.store.set(cat.pattern, forKey: "pattern")
            self.store.set(cat.size.rawValue, forKey: "deskSize")
            self.loadCat()
        }
        flow.onNameChange = { [weak self] name in self?.store.set(name, forKey: "name") }
        flow.onFinish = { [weak self] name, login, edge, frame in
            self?.startOnboardingDrop(name: name, login: login, edge: edge, from: frame)
        }
        flow.onShowReport = { [weak self] report in self?.showReport(report) }
        let size = PetSize.allCases.first { $0.deskHeight == deskHeight } ?? .medium
        flow.start(cat: OnboardingCat(coat: coat, pattern: pattern, size: size),
                   needsDockAsk: forceDockAsk || (onboardingTestScenario == nil && coreDockGetRect == nil))
    }

    @objc func replayFirstLaunch() {
        store.removeObject(forKey: "firstLaunchDone")
        startOnboarding(forceDockAsk: false)
    }

    @objc func replayWithDockAsk() {
        store.removeObject(forKey: "firstLaunchDone")
        startOnboarding(forceDockAsk: true)
    }

    var loginEnabled: Bool {
        if onboardingTestScenario != nil || menuTest { return testLogin ?? false }
        guard #available(macOS 13.0, *) else { return false }
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    func toggleLogin() {
        setLoginEnabled(!loginEnabled)
        menuPopover.refresh()
    }

    private func setLoginEnabled(_ enabled: Bool) {
        if onboardingTestScenario != nil || menuTest {
            testLogin = enabled
            print("LOGIN set \(enabled)")
            fflush(stdout)
            return
        }
        if #available(macOS 13.0, *) {
            guard enabled != loginEnabled else { return }
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                logLoginFailure(error.localizedDescription)
            }
        } else if enabled {
            logLoginFailure("Open at login requires macOS 13 or later.")
        }
    }

    private func logLoginFailure(_ message: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NightPetPreview.log")
        let entry = "\(ISO8601DateFormatter().string(from: Date())) Open at login: \(message)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(entry.utf8))
            try? handle.close()
        } else {
            try? entry.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func startOnboardingDrop(name: String, login: Bool?, edge: Bool?, from frame: CGRect) {
        store.set(name, forKey: "name")
        if let login { setLoginEnabled(login) }
        if let edge { store.set(edge ? "edge" : "dock", forKey: "dockMode") }

        let origin = CGPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2)
        panel.setFrameOrigin(origin)
        let screen = screen()
        let f = screen.frame
        let dock = dockRect()
        let standsOnDock = store.string(forKey: "dockMode") != "edge"
        let dockCenter = dock.flatMap { d -> CGFloat? in
            guard standsOnDock, d.intersects(f), d.width > d.height, d.minY <= f.minY + 1 else { return nil }
            return d.midX
        }
        let center = dockCenter ?? frame.midX
        let x = min(max(center - panel.frame.width / 2, f.minX), f.maxX - panel.frame.width)
        panel.setFrameOrigin(CGPoint(x: x, y: f.minY))
        let target = CGPoint(x: x, y: house().floor)
        settle(2...4)
        view.mirrored = false
        view.frameKey = "squash"
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        onboardingDrop = OnboardingDrop(start: ProcessInfo.processInfo.systemUptime, source: origin, target: target,
                                        name: name, reduceMotion: onboardingShouldReduceMotion(),
                                        skipped: login == nil)
    }

    func tickOnboardingDrop() {
        guard var drop = onboardingDrop else { return }
        let motion = FirstLaunchMotion.self
        let elapsed = ProcessInfo.processInfo.systemUptime - drop.start
        guard elapsed >= motion.windowFade else { return }

        if drop.reduceMotion {
            let progress = min(1, (elapsed - motion.windowFade) / motion.reducedCatFade)
            view.frameKey = "idle"
            panel.setFrameOrigin(drop.target)
            panel.alphaValue = progress
            if !panel.isVisible { panel.orderFrontRegardless() }
            if progress == 1 {
                placeOnboardingCat(&drop)
                finishOnboardingDrop(drop)
                return
            }
        } else {
            let fall = min(1, max(0, (elapsed - motion.fall) / (motion.landing - motion.fall)))
            let distance = fall * fall
            let settling = max(0, (elapsed - motion.landing) / (motion.bubble - motion.landing))
            let bounce = settling < 1 ? sin(.pi * settling) * (1 - settling) * PetTokens.space16 : 0
            let x = drop.source.x + (drop.target.x - drop.source.x) * distance
            let y = drop.source.y + (drop.target.y - drop.source.y) * distance + bounce
            panel.setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
            panel.alphaValue = 1
            if !panel.isVisible { panel.orderFrontRegardless() }
            if elapsed < motion.landing {
                view.frameKey = fall > 0 ? "held" : "squash"
                view.onboardingStretch = 1 + 0.12 * fall
            } else if elapsed < motion.bubble {
                if !drop.placed { placeOnboardingCat(&drop) }
                view.frameKey = settling < 0.3 ? "squash" : "idle"
                view.onboardingStretch = 1
                view.onboardingImpact = settling
            } else {
                if !drop.placed { placeOnboardingCat(&drop) }
                view.frameKey = "idle"
                view.onboardingImpact = nil
                view.onboardingStretch = 1
                if !drop.greeted {
                    showGreeting(drop.name)
                    drop.greeted = true
                    panel.ignoresMouseEvents = false
                }
                if elapsed >= motion.hint { finishOnboardingDrop(drop); return }
            }
        }
        view.needsDisplay = true
        onboardingDrop = drop
    }

    private func placeOnboardingCat(_ drop: inout OnboardingDrop) {
        drop.placed = true
        store.set(true, forKey: "firstLaunchDone")
        if !panel.isVisible { panel.orderFrontRegardless() }
        menuPopover.refresh()
    }

    private func finishOnboardingDrop(_ drop: OnboardingDrop) {
        onboardingDrop = nil
        panel.setFrameOrigin(drop.target)
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        if nightStart != nil {
            nap(1...2)
            modeUntil = .distantFuture
        } else {
            settle(2...4)
            touched()
        }
        if !drop.greeted { showGreeting(drop.name) }
        showGoodNightHint(peek: !drop.skipped, blink: !drop.reduceMotion)
    }

    private func onboardingOverlay<Content: View>(_ content: Content) -> NSPanel {
        let host = NSHostingView(rootView: content.fixedSize())
        let overlay = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        overlay.isReleasedWhenClosed = false
        overlay.level = .popUpMenu
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.collectionBehavior = [.canJoinAllSpaces, .stationary]
        overlay.contentView = host
        return overlay
    }

    private func showGreeting(_ name: String) {
        dismissGreeting()
        let bubble = onboardingOverlay(
            Text("Hi, I'm \(name)! Pet me.")
                .font(PetTokens.font(PetTokens.small))
                .foregroundStyle(PetTokens.surface)
                .padding(.horizontal, PetTokens.space8)
                .padding(.vertical, FirstLaunchGeometry.dotGap)
                .background(PetTokens.onSurface)
        )
        bubble.ignoresMouseEvents = true
        greeting = bubble
        placeGreeting(bubble)
        bubble.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self, weak bubble] in
            guard let self, let bubble, self.greeting === bubble else { return }
            self.dismissGreeting()
        }
    }

    func placeGreeting(_ bubble: NSPanel) {
        let f = screen().visibleFrame
        let x = min(max(panel.frame.midX - bubble.frame.width / 2, f.minX), f.maxX - bubble.frame.width)
        let top = panel.frame.minY + view.footprint.height * view.scale + view.jump + PetTokens.space6
        bubble.setFrameOrigin(CGPoint(x: x.rounded(), y: min(top, f.maxY - bubble.frame.height).rounded()))
    }

    func dismissGreeting() {
        greeting?.orderOut(nil)
        greeting = nil
    }

    private func showGoodNightHint(peek: Bool, blink: Bool) {
        hintMovesToPeek = peek
        guard let button = item.button, let window = button.window else {
            if peek { startOnboardingPeek() }
            return
        }
        let hint = onboardingOverlay(
            Button { [weak self] in self?.dismissGoodNightHint() } label: {
                Text("Tonight, click me and press Good night.")
                    .font(PetTokens.font(PetTokens.small))
                    .foregroundStyle(PetTokens.onSurface)
                    .padding(.horizontal, PetTokens.space8)
                    .padding(.vertical, FirstLaunchGeometry.dotGap)
                    .frame(width: FirstLaunchGeometry.hintWidth)
                    .background(PetTokens.surface)
                    .overlay { Rectangle().strokeBorder(PetTokens.primary, lineWidth: PetTokens.controlBorder) }
            }
            .buttonStyle(.plain)
        )
        goodNightHint = hint
        let status = window.convertToScreen(button.convert(button.bounds, to: nil))
        let f = window.screen?.frame ?? screen().frame
        let x = min(max(status.midX - hint.frame.width / 2, f.minX), f.maxX - hint.frame.width)
        hint.setFrameOrigin(CGPoint(x: x.rounded(), y: (status.minY - hint.frame.height - PetTokens.space6).rounded()))
        hint.orderFrontRegardless()
        if blink {
            for (delay, close) in [(0.0, true), (0.12, false), (0.25, true), (0.37, false)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak hint] in
                    guard let self, let hint, self.goodNightHint === hint else { return }
                    if close, let image = self.view.frames["iconsleep"] {
                        self.item.button?.image = crisp(image, height: MenuGeometry.barIconHeight)
                    } else { self.updateIcon() }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self, weak hint] in
            guard let self, let hint, self.goodNightHint === hint else { return }
            self.dismissGoodNightHint()
        }
    }

    func dismissGoodNightHint() {
        guard let hint = goodNightHint else { return }
        hint.orderOut(nil)
        goodNightHint = nil
        updateIcon()
        if hintMovesToPeek { startOnboardingPeek() }
    }

    private func startOnboardingPeek() {
        guard let flow = onboarding, !readingOnboardingPeek else { return }
        hintMovesToPeek = false
        readingOnboardingPeek = true
        let end = Date()
        let start = end.addingTimeInterval(-12 * 3600)
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak flow] in
            let report = NightReader.read(from: start, to: end)
            DispatchQueue.main.async { [weak self, weak flow] in
                guard let self, let flow, self.onboarding === flow else { return }
                self.readingOnboardingPeek = false
                flow.showPeek(report)
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
