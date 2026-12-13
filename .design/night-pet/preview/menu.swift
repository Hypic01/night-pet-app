import AppKit
import SwiftUI

private typealias Tokens = PetTokens
private typealias Geometry = MenuGeometry

private final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class MenuPopover: NSObject, NSWindowDelegate {
    private weak var app: AppDelegate?
    private let state = MenuState()
    private var panel: MenuPanel?
    private var globalMonitor: Any?
    private var localMonitor: Any?

    init(app: AppDelegate) {
        self.app = app
    }

    func toggle(from button: NSStatusBarButton, testing: Bool) {
        if panel != nil {
            close()
            return
        }
        guard let app, let window = button.window, let screen = window.screen else { return }
        app.dismissGoodNightHint()
        state.testing = testing
        state.tab = .color
        state.values = MenuValues(app: app)

        let content = MenuView(state: state, action: { [weak self] in self?.perform($0) })
        let host = NSHostingView(rootView: AnyView(content))
        let size = host.fittingSize
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let bounds = screen.frame
        let top = min(bounds.maxY, anchor.minY - Geometry.anchorGap).rounded(.down)
        let availableHeight = top - bounds.minY
        guard availableHeight > 0 else { return }
        let height = min(size.height.rounded(.up), availableHeight)
        if size.height > height {
            host.rootView = AnyView(ScrollView { content }.frame(width: size.width, height: height))
        }
        let x = min(max(anchor.minX.rounded(.down), bounds.minX), bounds.maxX - size.width)
        let frame = CGRect(x: x, y: top - height, width: size.width, height: height)
        let panel = MenuPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.contentView = host
        panel.setFrame(frame, display: false)
        panel.delegate = self
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)

        let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDown) { [weak self] _ in
            self?.outsideClick()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [mouseDown, .keyDown]) { [weak self, weak button] event in
            guard let self, let panel = self.panel else { return event }
            if event.type == .keyDown {
                if event.window === panel, self.handleKey(event) { return nil }
            } else if event.window !== panel {
                // Let the status button's action handle its own click.
                if let button, event.type == .leftMouseDown, event.window === button.window,
                   button.bounds.contains(button.convert(event.locationInWindow, from: nil)) {
                    self.close()
                    return nil
                }
                self.outsideClick()
            }
            return event
        }
    }

    func refresh() {
        guard panel != nil, let app else { return }
        state.values = MenuValues(app: app)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func close() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        let closing = panel
        panel = nil
        closing?.delegate = nil
        closing?.orderOut(nil)
        state.draft = nil
    }

    private func outsideClick() {
        close()
    }

    private func escape() {
        if state.draft != nil { state.draft = nil }
        else { close() }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "d": perform(.drop)
            case "w": perform(.wander)
            case "q": perform(.quit)
            default: return false
            }
            return true
        }
        if event.charactersIgnoringModifiers == "\u{1B}" {
            escape()
            return true
        }
        switch event.specialKey {
        case .leftArrow where state.draft == nil:
            moveTab(by: -1)
        case .rightArrow where state.draft == nil:
            moveTab(by: 1)
        default:
            return false
        }
        return true
    }

    private func moveTab(by direction: Int) {
        let tabs = OnboardingState.Tab.allCases
        guard let current = tabs.firstIndex(of: state.tab) else { return }
        state.tab = tabs[(current + direction + tabs.count) % tabs.count]
    }
}

private struct MenuValues {
    var cat = OnboardingCat()
    var name = "Pudding"
    var nights = 3
    var steps = 1_315
    var hasReport = true
    var wander = true
    var desktop = true
    var login = false
    var shortNights = false
    var boredFast = true

    init() {}

    init(app: AppDelegate) {
        let size = PetSize.allCases.first { $0.deskHeight == app.deskHeight } ?? .medium
        cat = OnboardingCat(coat: app.coat, pattern: app.pattern, size: size)
        name = app.store.string(forKey: "name") ?? ""
        nights = app.store.integer(forKey: "nights")
        steps = app.store.integer(forKey: "aiSteps")
        hasReport = app.lastReport != nil
        wander = app.wander
        desktop = app.panel.isVisible
        login = app.loginEnabled
        shortNights = app.minNight == 0
        boredFast = app.boredAfter < 60
    }
}

private final class MenuState: ObservableObject {
    @Published var values = MenuValues()
    @Published var tab = OnboardingState.Tab.color
    @Published var draft: String?
    var testing = false
    var snapshot = false
}

private enum MenuAction {
    case goodNight, report, wander, desktop, login, drop, quit
    case replay, replayDock, previewReport, shortNights, boredFast
    case coat(String), pattern(String), size(PetSize)
    case rename, editName(String), saveName, tab(OnboardingState.Tab)
}

private extension MenuPopover {
    func perform(_ action: MenuAction) {
        guard let app else { return }
        switch action {
        case .goodNight:
            close()
            app.goodNight()
        case .coat(let coat):
            app.setCoat(coat)
        case .pattern(let pattern):
            app.setPattern(pattern)
        case .size(let size):
            app.setDesk(size)
        case .rename:
            state.draft = state.values.name
        case .editName(let name):
            state.draft = String(name.prefix(OnboardingState.nameLimit))
        case .saveName:
            let name = state.draft?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            state.draft = nil
            if !name.isEmpty { app.setPetName(name) }
        case .tab(let tab):
            state.tab = tab
        case .report:
            guard app.lastReport != nil else { return }
            close()
            app.showLastReport()
        case .wander:
            app.toggleWander()
        case .desktop:
            app.toggleDesk()
        case .login:
            app.toggleLogin()
        case .drop:
            close()
            app.dropFromSky()
        case .quit:
            close()
            NSApp.terminate(nil)
        case .replay:
            close()
            app.replayFirstLaunch()
        case .replayDock:
            close()
            app.replayWithDockAsk()
        case .previewReport:
            close()
            app.previewReport()
        case .shortNights:
            app.toggleShortNights()
        case .boredFast:
            app.toggleBored()
        }
    }
}

private struct GoodNightButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !onboardingShouldReduceMotion()
                         ? FirstLaunchMotion.pressedScale : 1)
    }
}

private struct MenuView: View {
    @ObservedObject var state: MenuState
    var action: (MenuAction) -> Void = { _ in }
    @FocusState private var renameFocused: Bool

    private var values: MenuValues { state.values }

    var body: some View {
        VStack(spacing: Geometry.blockGap) {
            goodNight
            framed(padding: Geometry.blockPadding) { catBlock }
            framed(padding: Geometry.listPadding) { options }
            if state.testing {
                framed(padding: Geometry.listPadding) { testingOptions }
            }
        }
        .font(Tokens.font(Tokens.body))
        .foregroundStyle(Tokens.onSurface)
        .buttonStyle(.plain)
        .padding(Geometry.ring)
        .padding([.bottom, .trailing], Geometry.shadow)
        .fixedSize(horizontal: true, vertical: true)
    }

    private func framed<Content: View>(padding: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.vertical, padding)
            .padding(.horizontal, Geometry.horizontalPadding)
            .frame(width: Geometry.width - Tokens.windowBorder * 2)
            .background(Tokens.surface)
            .padding(Tokens.windowBorder)
            .background(Tokens.onSurface)
            .background {
                Rectangle().fill(Tokens.surface).padding(-Geometry.ring)
            }
            .background {
                Rectangle().fill(Tokens.line).padding(-Geometry.ring)
                    .offset(x: Geometry.shadow, y: Geometry.shadow)
            }
    }

    private var goodNight: some View {
        Button { action(.goodNight) } label: {
            HStack(spacing: Geometry.horizontalPadding) {
                MenuPixelIcon(.moon, scale: Geometry.moonScale, color: Tokens.surface)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Good night").font(Tokens.font(Tokens.title)).foregroundStyle(Tokens.surface)
                    Text("Screens and sound off").font(Tokens.font(Tokens.small)).foregroundStyle(Tokens.line)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Geometry.blockPadding)
            .padding(.horizontal, Geometry.horizontalPadding)
            .frame(width: Geometry.width - Tokens.windowBorder * 2)
            .background(Tokens.primary)
            .padding(Tokens.windowBorder)
            .background(Tokens.primary)
            .background {
                Rectangle().fill(Tokens.onSurface)
                    .offset(x: Tokens.buttonShadow, y: Tokens.buttonShadow)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GoodNightButtonStyle())
    }

    private var catBlock: some View {
        VStack(spacing: 0) {
            catName
            sprite(values.cat, dimensions: FirstLaunchGeometry.cat, scale: values.cat.size.previewScale)
                .frame(height: FirstLaunchGeometry.cat.height * PetSize.large.previewScale, alignment: .bottom)
            Text(values.cat.caption)
                .padding(.top, Tokens.space6)
                .padding(.bottom, Tokens.space8)
            tabs
            picker
            let locale = state.snapshot ? Locale(identifier: "en_US") : .current
            let steps = values.steps.formatted(.number.locale(locale))
            Text("Night \(values.nights) · \(steps) \(values.steps == 1 ? "AI step" : "AI steps")")
                .font(Tokens.font(Tokens.small))
                .foregroundStyle(Tokens.muted)
                .padding(.top, Tokens.space8)
        }
    }

    private var catName: some View {
        let title = values.name.isEmpty ? "Name your cat" : values.name
        return ZStack {
            Text(verbatim: title)
                .font(Tokens.font(Tokens.title))
                .lineLimit(1)
                .padding(.vertical, Tokens.space4)
                .hidden()
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .overlay {
            if let draft = state.draft {
                Group {
                    if state.snapshot {
                        Text(verbatim: draft.isEmpty ? " " : draft)
                    } else {
                        TextField("Name", text: Binding(
                            get: { state.draft ?? "" },
                            set: { action(.editName($0)) }
                        ))
                        .accessibilityLabel("Name")
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .tint(Tokens.primary)
                        .focused($renameFocused)
                        .onAppear { renameFocused = true }
                        .onSubmit { action(.saveName) }
                    }
                }
                .lineLimit(1)
                .font(Tokens.font(Tokens.input))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, Tokens.space8)
                .background(Tokens.line)
                .overlay { Rectangle().strokeBorder(Tokens.onSurface, lineWidth: Tokens.controlBorder) }
            } else {
                Button { action(.rename) } label: {
                    Text(verbatim: title)
                        .font(Tokens.font(Tokens.title))
                        .foregroundStyle(values.name.isEmpty ? Tokens.muted : Tokens.primary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: -Tokens.controlBorder) {
            ForEach(OnboardingState.Tab.allCases, id: \.self) { tab in
                let selected = tab == state.tab
                Button { action(.tab(tab)) } label: {
                    Text(tab.rawValue)
                        .font(Tokens.font(Tokens.small))
                        .foregroundStyle(selected ? Tokens.surface : Tokens.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Tokens.space4)
                        .background(selected ? Tokens.primary : Tokens.surface)
                        .overlay {
                            Rectangle().strokeBorder(selected ? Tokens.primary : Tokens.line,
                                                     lineWidth: Tokens.controlBorder)
                        }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .zIndex(selected ? 1 : 0)
            }
        }
        .padding(.bottom, -Tokens.controlBorder)
    }

    private var picker: some View {
        Group {
            switch state.tab {
            case .color: colorOptions
            case .pattern: patternOptions
            case .size: sizeOptions
            }
        }
        .padding(Geometry.panelPadding)
        .frame(maxWidth: .infinity, minHeight: FirstLaunchGeometry.pickerHeight)
        .overlay { Rectangle().strokeBorder(Tokens.primary, lineWidth: Tokens.controlBorder) }
    }

    private var colorOptions: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Tokens.space4), count: Geometry.swatchColumns),
                  spacing: Tokens.space4) {
            ForEach(coats, id: \.self) { coat in
                let cat = OnboardingCat(coat: coat, pattern: values.cat.pattern)
                let selected = coat == values.cat.coat
                Button { action(.coat(coat)) } label: {
                    swatch(cat)
                        .padding(Tokens.controlBorder)
                        .padding(Tokens.controlBorder)
                        .overlay {
                            Rectangle().strokeBorder(selected ? Tokens.primary : .clear, lineWidth: Tokens.controlBorder)
                        }
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(coat.capitalized)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(coat.capitalized)
            }
        }
    }

    private var patternOptions: some View {
        HStack(spacing: Tokens.space4) {
            ForEach(patterns, id: \.self) { pattern in
                let cat = OnboardingCat(coat: values.cat.coat, pattern: pattern)
                let selected = pattern == values.cat.pattern
                Button { action(.pattern(pattern)) } label: {
                    VStack(spacing: 1) {
                        swatch(cat)
                        Text(pattern.capitalized).font(Tokens.font(Tokens.small))
                    }
                    .padding(.vertical, Tokens.controlBorder)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        Rectangle().strokeBorder(selected ? Tokens.primary : Tokens.line, lineWidth: Tokens.controlBorder)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var sizeOptions: some View {
        HStack(spacing: -Tokens.controlBorder) {
            ForEach(PetSize.allCases, id: \.self) { size in
                let selected = size == values.cat.size
                Button { action(.size(size)) } label: {
                    Text(size.rawValue)
                        .font(Tokens.font(Tokens.input))
                        .foregroundStyle(selected ? Tokens.surface : Tokens.onSurface)
                        .padding(.horizontal, Tokens.space16 + Tokens.space6)
                        .padding(.vertical, Tokens.space6)
                        .background(selected ? Tokens.primary : Tokens.surface)
                        .overlay {
                            Rectangle().strokeBorder(selected ? Tokens.primary : Tokens.line, lineWidth: Tokens.controlBorder)
                        }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .zIndex(selected ? 1 : 0)
            }
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            row("Last morning report", .report, icon: .doc, enabled: values.hasReport, chevron: true)
            row("Wander around", .wander, icon: .wander, isOn: values.wander)
            row("Show on desktop", .desktop, icon: .eye, isOn: values.desktop)
            row("Open at login", .login, emptyIcon: true, isOn: values.login)
            row("Drop from the sky", .drop, icon: .drop)
            row("Quit", .quit, icon: .power)
        }
    }

    private var testingOptions: some View {
        VStack(spacing: 0) {
            row("Replay first launch", .replay)
            row("Replay first launch with Dock ask", .replayDock)
            row("Preview a morning report (last 8 hours)", .previewReport)
            row("Any screen-off counts as a night", .shortNights, isOn: values.shortNights)
            row("Gets bored fast (30 sec)", .boredFast, isOn: values.boredFast)
        }
        .font(Tokens.font(Tokens.small))
    }

    private func row(_ title: String, _ command: MenuAction, icon: MenuPixelIcon.Kind? = nil,
                     emptyIcon: Bool = false, enabled: Bool = true, chevron: Bool = false, isOn: Bool? = nil) -> some View {
        let rowColor = enabled ? Tokens.onSurface : Tokens.muted
        return Button { action(command) } label: {
            HStack(spacing: Geometry.iconGap) {
                if let icon {
                    MenuPixelIcon(icon, scale: Geometry.listIconScale, color: rowColor)
                } else if emptyIcon {
                    let iconSize = MenuPixelIcon.Kind.doc.dimensions
                    Color.clear
                        .frame(width: iconSize.width * Geometry.listIconScale,
                               height: iconSize.height * Geometry.listIconScale)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .foregroundStyle(rowColor)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if chevron { Text("›").foregroundStyle(Tokens.muted).accessibilityHidden(true) }
                if let isOn { switchMark(isOn).accessibilityHidden(true) }
            }
            .frame(minHeight: Geometry.rowHeight)
            .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityValue(isOn.map { $0 ? "On" : "Off" } ?? "")
    }

    private func switchMark(_ isOn: Bool) -> some View {
        let edge = isOn ? Tokens.primary : Tokens.muted
        return ZStack(alignment: isOn ? .trailing : .leading) {
            Rectangle().fill(isOn ? Tokens.primary : Tokens.surface)
            Rectangle().strokeBorder(edge, lineWidth: Tokens.controlBorder)
            Rectangle().fill(isOn ? Tokens.surface : edge)
                .frame(width: Geometry.switchKnob, height: Geometry.switchKnob)
                .padding(.horizontal, Tokens.space4)
        }
        .frame(width: Geometry.switchSize.width, height: Geometry.switchSize.height)
    }

    private func swatch(_ cat: OnboardingCat) -> some View {
        sprite(cat, frame: "icon", dimensions: FirstLaunchGeometry.icon, scale: Geometry.swatchScale)
    }

    private func sprite(_ cat: OnboardingCat, frame: String = "idle", dimensions: CGSize, scale: CGFloat) -> some View {
        Group {
            if let image = cat.sprite(frame) { Image(nsImage: image).interpolation(.none).resizable() }
            else { Color.clear }
        }
        .frame(width: dimensions.width * scale, height: dimensions.height * scale)
        .accessibilityHidden(true)
    }
}

private struct MenuPixelIcon: View {
    enum Kind {
        case moon, doc, wander, eye, drop, power

        // These grids are the PIX icons from menu-combo/build.py.
        var grid: [String] {
            switch self {
            case .moon:
                ["....###...", "..####....", ".####.....", ".###......", "####......",
                 "####......", ".###......", ".####.....", "..####....", "....###..."]
            case .doc:
                ["######..", "#....##.", "#.....#.", "#.###.#.", "#.....#.", "#.###.#.", "#.....#.", "#######."]
            case .wander:
                ["........", "..#..#..", ".##..##.", "########", ".##..##.", "..#..#..", "........", "........"]
            case .eye:
                ["........", "..####..", ".##..##.", "##.##.##", "##.##.##", ".##..##.", "..####..", "........"]
            case .drop:
                ["...##...", "...##...", "...##...", ".######.", "..####..", "...##...", "........", "########"]
            case .power:
                ["...##...", ".#.##.#.", "#..##..#", "#......#", "#......#", "#......#", ".#....#.", "..####.."]
            }
        }

        var dimensions: CGSize {
            CGSize(width: grid[0].count, height: grid.count)
        }
    }

    let kind: Kind
    let scale: CGFloat
    let color: Color

    init(_ kind: Kind, scale: CGFloat, color: Color) {
        self.kind = kind
        self.scale = scale
        self.color = color
    }

    var body: some View {
        Canvas { context, _ in
            var pixels = Path()
            for (y, row) in kind.grid.enumerated() {
                for (x, pixel) in row.enumerated() where pixel == "#" {
                    pixels.addRect(CGRect(x: CGFloat(x) * scale, y: CGFloat(y) * scale,
                                          width: scale, height: scale))
                }
            }
            context.fill(pixels, with: .color(color), style: FillStyle(antialiased: false))
        }
        .frame(width: kind.dimensions.width * scale, height: kind.dimensions.height * scale)
        .accessibilityHidden(true)
    }
}

@MainActor
func renderMenu(to directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    func write(_ filename: String, configure: (MenuState) -> Void = { _ in }) throws {
        let state = MenuState()
        state.snapshot = true
        configure(state)
        let renderer = ImageRenderer(content: MenuView(state: state))
        renderer.scale = FirstLaunchGeometry.renderScale
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: filename])
        }
        try png.write(to: directory.appendingPathComponent(filename), options: .atomic)
        print("Wrote \(filename) (\(image.width) × \(image.height))")
    }

    try write("1-color.png")
    try write("2-pattern.png") { $0.tab = .pattern }
    try write("3-size.png") { $0.tab = .size }
    try write("4-rename.png") { $0.draft = "Biscuit" }
    try write("5-no-name.png") { $0.values.name = "" }
    try write("6-no-report.png") { $0.values.hasReport = false }
    try write("7-testing.png") { $0.testing = true }
}

extension MenuPopover {
    func runSelfTest() {
        waitForStatusItem(until: .now() + 5)
    }

    private func waitForStatusItem(until deadline: DispatchTime) {
        guard let app else { exit(1) }
        if let window = app.item.button?.window, window.frame.height > 0 {
            runPlacedSelfTest(app: app)
            return
        }
        guard DispatchTime.now() < deadline else {
            print("FAIL status item was never placed")
            exit(1)
        }
        DispatchQueue.main.asyncAfter(deadline: min(.now() + 0.1, deadline)) {
            self.waitForStatusItem(until: deadline)
        }
    }

    private func runPlacedSelfTest(app: AppDelegate) {
        var failures = 0

        func expect(_ passes: Bool, _ label: String) {
            if !passes { failures += 1 }
            print("\(passes ? "PASS" : "FAIL") \(label)")
        }

        app.toggleMenu(testing: false)
        expect(panel?.isVisible == true, "opening shows the panel")
        expect(!state.testing, "normal click hides the testing block")
        if let panel, let button = app.item.button, let window = button.window, let screen = window.screen {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            let gap = anchor.minY - panel.frame.maxY
            expect(gap >= 0 && gap <= Tokens.space8, "panel top is within 8 pt below the status item (gap \(gap))")
            expect(screen.visibleFrame.contains(panel.frame), "panel fits inside the visible frame")
            expect(panel.level.rawValue > app.panel.level.rawValue, "panel level is above the desktop cat")
            expect(panel.collectionBehavior.contains(.fullScreenAuxiliary), "panel joins full-screen Spaces")
        } else {
            expect(false, "panel or status item screen unavailable for geometry checks")
        }

        perform(.coat("mint"))
        expect(app.store.string(forKey: "coat") == "mint" && app.coat == "mint" && state.values.cat.coat == "mint",
               "mint coat saves and updates")
        perform(.pattern("tabby"))
        expect(app.store.string(forKey: "pattern") == "tabby" && app.pattern == "tabby" && state.values.cat.pattern == "tabby",
               "tabby pattern saves and updates")
        perform(.size(.large))
        let footprint = app.view.footprint.height
        let catHeight = footprint * app.view.scale
        let largeHeight = footprint * (PetSize.large.deskHeight / footprint).rounded()
        expect(app.store.string(forKey: "deskSize") == PetSize.large.rawValue && state.values.cat.size == .large
               && app.deskHeight == PetSize.large.deskHeight && catHeight == largeHeight,
               "L saves and resizes the desktop cat")

        let wander = app.wander
        perform(.wander)
        expect(app.wander != wander && state.values.wander == app.wander, "Wander around flips")
        perform(.wander)
        expect(app.wander == wander && state.values.wander == wander, "Wander around flips back")

        let desktop = app.panel.isVisible
        perform(.desktop)
        expect(app.panel.isVisible != desktop && state.values.desktop == app.panel.isVisible, "Show on desktop flips")
        perform(.desktop)
        expect(app.panel.isVisible == desktop && state.values.desktop == desktop, "Show on desktop flips back")

        perform(.login)
        expect(app.loginEnabled && state.values.login, "Open at login recorded true in the test stub")

        func rename(_ name: String) {
            perform(.rename)
            perform(.editName(name))
            perform(.saveName)
        }
        rename("Biscuit")
        expect(app.store.string(forKey: "name") == "Biscuit" && state.values.name == "Biscuit", "rename saves Biscuit")
        rename("")
        expect(app.store.string(forKey: "name") == "Biscuit", "empty rename keeps Biscuit")
        let longName = "abcdefghijklmnopqrst"
        rename(longName)
        let capped = String(longName.prefix(OnboardingState.nameLimit))
        expect(app.store.string(forKey: "name") == capped && state.values.name == capped, "20-letter rename saves 12 letters")

        perform(.rename)
        perform(.editName("Pudding"))
        escape()
        expect(state.draft == nil && panel?.isVisible == true && app.store.string(forKey: "name") == capped,
               "Esc cancels rename and keeps the panel open")
        escape()
        expect(panel == nil, "next Esc closes the panel")
        app.toggleMenu(testing: true)
        expect(panel?.isVisible == true, "panel reopens")
        expect(state.testing, "Option click shows the testing block")
        outsideClick()
        expect(panel == nil, "outside-click handler closes the panel")

        let name = app.store.string(forKey: "name") ?? ""
        let size = app.store.string(forKey: "deskSize") ?? ""
        print("RESULT name=\(name) coat=\(app.coat) pattern=\(app.pattern) size=\(size) catHeight=\(catHeight) wander=\(app.wander) desktop=\(app.panel.isVisible) login=\(app.loginEnabled)")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
