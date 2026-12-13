import AppKit
import SwiftUI

private typealias Tokens = PetTokens
private typealias Geometry = FirstLaunchGeometry

func count(_ number: Int, _ singular: String, _ plural: String) -> String {
    "\(number) \(number == 1 ? singular : plural)"
}

func onboardingShouldReduceMotion() -> Bool {
    ProcessInfo.processInfo.environment["NIGHTPET_REDUCE_MOTION"] == "1"
        || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
}

struct OnboardingCat {
    var coat = "orange"
    var pattern = "socks"
    var size = PetSize.medium

    var caption: String { "\(coat.capitalized) \(pattern)" }

    func sprite(_ frame: String = "idle") -> NSImage? {
        let path = "\(catFolder)/\(coat)-\(pattern)"
        return asset(frame == "idle" ? path : "\(path)-\(frame)")
    }
}

final class OnboardingState: ObservableObject {
    enum Page: Int { case wake = 1, pick, name, dock, peek }
    enum Tab: String, CaseIterable { case color = "Color", pattern = "Pattern", size = "Size" }

    static let names = ["Mochi", "Bean", "Miso", "Toast", "Nori", "Pudding", "Biscuit", "Tofu", "Pixel", "Noodle", "Peanut", "Dumpling"]
    static let nameLimit = 12

    @Published var page = Page.wake
    @Published var cat = OnboardingCat()
    @Published var name = ""
    @Published var tab = Tab.color
    @Published var asleep = false
    @Published var alternateSleepFrame = false
    @Published var wakeFrame: String?
    @Published var login = true
    @Published var finishingAction: OnboardingAction?
    @Published var reduceMotion = false
    var snapshot = false
    var needsDockAsk = false
    var report: NightReport?

    var leaving: Bool { finishingAction != nil }
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var sleepFrame: String { alternateSleepFrame ? "sleep2" : "sleep" }
    var dropTitle: String { "Put \(trimmedName) on my Dock" }

    func shuffle() {
        name = Self.names.filter { $0 != name }.randomElement() ?? Self.names[0]
    }
}

enum OnboardingAction: Equatable {
    case wake, skip, advance, notNow, openSettings, showReport, catChanged
}

private struct PixelButtonStyle: ButtonStyle {
    var primary = false
    var selected = false
    var quiet = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let highlighted = (primary || selected) && enabled
        configuration.label
            .foregroundStyle(highlighted ? Tokens.surface : (enabled ? Tokens.onSurface : Tokens.muted))
            .background(highlighted ? Tokens.primary : Tokens.surface)
            .overlay {
                Rectangle().strokeBorder(highlighted ? Tokens.primary : (quiet || !enabled ? Tokens.line : Tokens.onSurface),
                                         lineWidth: Tokens.controlBorder)
            }
            .background(alignment: .topLeading) {
                if !quiet {
                    Rectangle().fill(highlighted ? Tokens.onSurface : Tokens.line)
                        .offset(x: Tokens.buttonShadow, y: Tokens.buttonShadow)
                }
            }
            .scaleEffect(configuration.isPressed && !quiet && !onboardingShouldReduceMotion()
                         ? FirstLaunchMotion.pressedScale : 1)
    }
}

private struct Sprite: View {
    let image: NSImage?
    let dimensions: CGSize
    let scale: CGFloat

    var body: some View {
        Group {
            if let image { Image(nsImage: image).interpolation(.none).resizable() }
            else { Color.clear }
        }
        .frame(width: dimensions.width * scale, height: dimensions.height * scale)
        .accessibilityHidden(true)
    }
}

private struct Room: View {
    let cat: OnboardingCat
    let frame: String
    var asleep = false
    var comparison = false
    var edge = false

    private let moon = [
        "....###...", "..####....", ".####.....", ".###......", "####......",
        "####......", ".###......", ".####.....", "..####....", "....###..."
    ]

    private var moonWindow: some View {
        Canvas { context, size in
            for (index, point) in Geometry.starPoints.enumerated() {
                let origin = CGPoint(x: (point.0 * size.width).rounded(), y: (point.1 * size.height).rounded())
                let star = CGRect(origin: origin, size: CGSize(width: Tokens.windowBorder, height: Tokens.windowBorder))
                context.fill(Path(star), with: .color(index % 3 == 2 ? Tokens.muted : Tokens.onSurface))
            }
            let mullion = CGRect(x: (size.width / 2).rounded(), y: .zero,
                                 width: Tokens.windowBorder, height: size.height)
            context.fill(Path(mullion), with: .color(Tokens.onSurface))
            let x = ((size.width + Geometry.moonOffset - CGFloat(moon[0].count) * Geometry.moonPixel) / 2).rounded()
            let y = ((size.height - CGFloat(moon.count) * Geometry.moonPixel) / 2).rounded()
            for (row, pixels) in moon.enumerated() {
                for (column, pixel) in pixels.enumerated() where pixel == "#" {
                    let rect = CGRect(x: x + CGFloat(column) * Geometry.moonPixel, y: y + CGFloat(row) * Geometry.moonPixel,
                                      width: Geometry.moonPixel, height: Geometry.moonPixel)
                    context.fill(Path(rect), with: .color(Tokens.primary))
                }
            }
        }
        .frame(width: Geometry.moonWindow.width + Tokens.windowBorder * 2,
               height: Geometry.moonWindow.height + Tokens.windowBorder * 2)
        .background(Tokens.surface)
        .overlay { Rectangle().strokeBorder(Tokens.onSurface, lineWidth: Tokens.windowBorder) }
    }

    private func dash(_ width: CGFloat) -> some View {
        Rectangle().fill(Tokens.muted).frame(width: width, height: Geometry.menuStrokeHeight)
    }

    private var miniMenu: some View {
        HStack(spacing: comparison ? Geometry.dotGap : Tokens.space6) {
            Spacer(minLength: .zero)
            dash(comparison ? Geometry.comparisonMenuDash : Geometry.menuDash)
            dash(comparison ? Geometry.comparisonMenuDash : Geometry.menuDash)
            // The board scales this icon fractionally. A full pixel scale keeps the edges crisp.
            Sprite(image: cat.sprite("icon"), dimensions: Geometry.icon, scale: 1)
            dash(comparison ? Geometry.comparisonWideDash : Geometry.menuWideDash)
        }
        .frame(height: max(Geometry.icon.height, comparison ? Geometry.comparisonMenuHeight : Geometry.menuHeight))
        .padding(.horizontal, Tokens.space6)
        .background(Tokens.surface)
        .clipped()
    }

    private var dock: some View {
        let tile = comparison ? Geometry.comparisonTile : Geometry.dockTile
        return HStack(spacing: comparison ? Tokens.windowBorder : Tokens.space6) {
            ForEach(0..<(comparison ? 5 : 7), id: \.self) { index in
                Rectangle().fill(index.isMultiple(of: 2) ? Tokens.muted : Tokens.primary)
                    .frame(width: tile + Tokens.controlBorder * 2, height: tile + Tokens.controlBorder * 2)
                    .overlay { Rectangle().strokeBorder(Tokens.onSurface, lineWidth: Tokens.controlBorder) }
            }
        }
        .padding(.horizontal, (comparison ? Geometry.dotGap : Tokens.space10) + Tokens.controlBorder)
        .padding(.vertical, comparison ? Tokens.windowBorder : Tokens.space6)
        .padding(.top, Tokens.controlBorder)
        .background(Tokens.surface)
        .overlay(alignment: .bottom) {
            Rectangle().strokeBorder(Tokens.muted, lineWidth: Tokens.controlBorder)
                .padding(.bottom, -Tokens.controlBorder)
        }
        .clipped()
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Tokens.line
                if !comparison {
                    Rectangle().fill(Tokens.surface)
                        .frame(height: Geometry.floorHeight + Tokens.controlBorder)
                        .overlay(alignment: .top) { Tokens.onSurface.frame(height: Tokens.controlBorder) }
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    moonWindow.offset(x: Geometry.moonOrigin.x, y: Geometry.moonOrigin.y)
                }
                miniMenu
                if asleep {
                    Text("Z z").font(Tokens.font(Tokens.input)).foregroundStyle(Tokens.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, (proxy.size.width * 0.28).rounded())
                        .padding(.top, Tokens.space10)
                }
                if comparison {
                    dock.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    Sprite(image: cat.sprite(frame), dimensions: Geometry.cat, scale: Geometry.comparisonScale)
                        .padding(.leading, edge ? Tokens.space4 : .zero)
                        .padding(.bottom, edge ? .zero : Geometry.comparisonCatBottom)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge ? .bottomLeading : .bottom)
                } else {
                    VStack(spacing: -Geometry.dockOverlap) {
                        Sprite(image: cat.sprite(frame), dimensions: Geometry.cat, scale: cat.size.previewScale)
                            .zIndex(1)
                        dock
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .frame(height: comparison ? Geometry.comparisonHeight : Geometry.roomHeight)
        .padding(Tokens.controlBorder)
        .overlay { Rectangle().strokeBorder(Tokens.onSurface, lineWidth: Tokens.controlBorder) }
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct ContentSizeKey: PreferenceKey {
    static let defaultValue = CGSize.zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

struct OnboardingView: View {
    @ObservedObject var state: OnboardingState
    var action: (OnboardingAction) -> Void = { _ in }
    var resize: (CGSize) -> Void = { _ in }

    private func heading(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: Tokens.space4) {
            Text(title).font(Tokens.font(Tokens.title)).foregroundStyle(Tokens.primary).accessibilityAddTraits(.isHeader)
            Text(subtitle).font(Tokens.font(Tokens.small)).foregroundStyle(Tokens.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ title: String, _ event: OnboardingAction, primary: Bool = false) -> some View {
        Button { action(event) } label: {
            Text(title).multilineTextAlignment(.center)
                .padding(.horizontal, Tokens.space14).padding(.vertical, Geometry.buttonInset)
        }
        .buttonStyle(PixelButtonStyle(primary: primary))
        .scaleEffect(state.finishingAction == event && !state.reduceMotion ? FirstLaunchMotion.pressedScale : 1)
        .animation(.easeOut(duration: FirstLaunchMotion.buttonPress), value: state.leaving)
    }

    private var dots: some View {
        let total = state.needsDockAsk ? 4 : 3
        let step = state.page.rawValue
        return HStack(spacing: Geometry.dotGap) {
            ForEach(1...total, id: \.self) { dot in
                Rectangle().fill(dot == step ? Tokens.primary : Tokens.line)
                    .frame(width: Tokens.space8, height: Tokens.space8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step) of \(total)")
    }

    private func footer<Buttons: View>(@ViewBuilder _ buttons: () -> Buttons) -> some View {
        HStack(spacing: Tokens.space10) {
            if state.page != .peek { dots }
            Spacer(minLength: .zero)
            buttons()
        }
        .padding(.top, Tokens.space4)
    }

    private var wake: some View {
        VStack(alignment: .leading, spacing: Tokens.space8) {
            heading("Someone is asleep on your Mac", "It wakes up with what your AI did overnight.")
            Room(cat: state.cat, frame: state.wakeFrame ?? state.sleepFrame, asleep: state.wakeFrame == nil)
            Text("your line here").font(Tokens.font(Tokens.small)).foregroundStyle(Tokens.muted)
                .frame(maxWidth: .infinity).padding(Tokens.space6)
                .overlay { Rectangle().stroke(Tokens.line, style: StrokeStyle(lineWidth: Tokens.controlBorder, dash: [Tokens.space4])) }
            footer {
                button("Skip", .skip)
                button("Wake it up", .wake, primary: true)
            }
            .disabled(state.wakeFrame != nil)
        }
    }

    private func selection<Label: View>(_ selected: Bool, choose: @escaping () -> Void,
                                        @ViewBuilder label: () -> Label) -> some View {
        Button(action: choose, label: label)
            .buttonStyle(PixelButtonStyle(selected: selected, quiet: true))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var picker: some View {
        VStack(spacing: .zero) {
            HStack(spacing: -Tokens.controlBorder) {
                ForEach(OnboardingState.Tab.allCases, id: \.self) { tab in
                    selection(state.tab == tab, choose: { state.tab = tab }) {
                        Text(tab.rawValue).frame(maxWidth: .infinity).padding(.vertical, Geometry.dotGap)
                    }
                    .zIndex(state.tab == tab ? 1 : 0)
                }
            }
            .font(Tokens.font(Tokens.small))
            Group {
                switch state.tab {
                case .color:
                    VStack(spacing: Tokens.space6) {
                        ForEach(Array([coats.prefix(5), coats.suffix(5)].enumerated()), id: \.offset) { _, row in
                            HStack {
                                ForEach(row, id: \.self) { coat in
                                    Button {
                                        state.cat.coat = coat
                                        action(.catChanged)
                                    } label: {
                                        Sprite(image: OnboardingCat(coat: coat).sprite("icon"),
                                               dimensions: Geometry.icon, scale: Tokens.swatch.width / Geometry.icon.width)
                                            .padding(Tokens.space4)
                                            .overlay {
                                                Rectangle().strokeBorder(state.cat.coat == coat ? Tokens.primary : .clear,
                                                                         lineWidth: Tokens.controlBorder)
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(coat.capitalized)
                                    .accessibilityAddTraits(state.cat.coat == coat ? .isSelected : [])
                                    if coat != row.last { Spacer(minLength: Tokens.space6) }
                                }
                            }
                        }
                    }
                case .pattern:
                    HStack(spacing: Tokens.space4) {
                        ForEach(patterns, id: \.self) { pattern in
                            selection(state.cat.pattern == pattern, choose: {
                                state.cat.pattern = pattern
                                action(.catChanged)
                            }) {
                                HStack(spacing: Tokens.space4) {
                                    Sprite(image: OnboardingCat(coat: state.cat.coat, pattern: pattern).sprite("icon"),
                                           dimensions: Geometry.icon, scale: 1)
                                    Text(pattern.capitalized)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, Tokens.space6)
                            }
                        }
                    }
                    .font(Tokens.font(Tokens.small))
                case .size:
                    HStack(spacing: -Tokens.controlBorder) {
                        ForEach(PetSize.allCases, id: \.self) { size in
                            selection(state.cat.size == size, choose: {
                                state.cat.size = size
                                action(.catChanged)
                            }) {
                                Text(size.rawValue).font(Tokens.font(Tokens.input))
                                    .padding(.horizontal, Geometry.menuWideDash).padding(.vertical, Tokens.space6)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(Tokens.space8)
            .frame(minHeight: Geometry.pickerHeight)
            .overlay { Rectangle().strokeBorder(Tokens.primary, lineWidth: Tokens.controlBorder) }
        }
    }

    private var pick: some View {
        VStack(alignment: .leading, spacing: Tokens.space6) {
            heading("Pick your cat", "You can change it later in the menu bar.")
            HStack(spacing: -Tokens.controlBorder) {
                ForEach([false, true], id: \.self) { asleep in
                    selection(state.asleep == asleep, choose: { state.asleep = asleep }) {
                        Text(asleep ? "Asleep" : "Awake").font(Tokens.font(Tokens.small))
                            .padding(.horizontal, Tokens.space14).padding(.vertical, Geometry.dotGap)
                    }
                    .zIndex(state.asleep == asleep ? 1 : 0)
                }
            }
            .frame(maxWidth: .infinity)
            Room(cat: state.cat, frame: state.asleep ? state.sleepFrame : "idle", asleep: state.asleep)
            Text(state.cat.caption).frame(maxWidth: .infinity).padding(.vertical, Tokens.space4)
            picker
            footer { button("Next", .advance, primary: true) }
        }
    }

    private var login: some View {
        Toggle(isOn: $state.login) {
            Text("Open Night pet when I log in").font(Tokens.font(Tokens.small))
        }
        .toggleStyle(PixelCheckbox())
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: Tokens.space8) {
            heading("What will you call it?", "You can change this later.")
            Room(cat: state.cat, frame: "idle")
            HStack(alignment: .bottom, spacing: Tokens.space8) {
                VStack(alignment: .leading, spacing: Tokens.space4) {
                    Text("Name").font(Tokens.font(Tokens.small)).foregroundStyle(Tokens.muted)
                    Group {
                        if state.snapshot {
                            Text(verbatim: state.name.isEmpty ? " " : state.name)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            TextField("Name", text: Binding(get: { state.name }, set: {
                                state.name = String($0.prefix(OnboardingState.nameLimit))
                            }))
                            .accessibilityLabel("Name")
                            .textFieldStyle(.plain)
                            .tint(Tokens.primary)
                            .onSubmit { if !state.trimmedName.isEmpty { action(.advance) } }
                        }
                    }
                    .font(Tokens.font(Tokens.input))
                    .padding(.horizontal, Tokens.space8).padding(.vertical, Tokens.space6)
                    .background(Tokens.line)
                    .overlay { Rectangle().strokeBorder(Tokens.onSurface, lineWidth: Tokens.controlBorder) }
                }
                Button { state.shuffle() } label: {
                    Text("Shuffle").padding(.horizontal, Tokens.space14).padding(.vertical, Geometry.buttonInset)
                }
                .buttonStyle(PixelButtonStyle())
            }
            if state.trimmedName.isEmpty {
                Text("Give it a name, or press Shuffle.").font(Tokens.font(Tokens.small)).foregroundStyle(Tokens.muted)
            }
            if !state.needsDockAsk { login }
            footer {
                button(state.needsDockAsk || state.trimmedName.isEmpty ? "Next" : state.dropTitle,
                       .advance, primary: true)
                    .disabled(state.trimmedName.isEmpty)
            }
        }
    }

    private var dock: some View {
        VStack(alignment: .leading, spacing: Tokens.space8) {
            heading("Let \(state.trimmedName) find your Dock", "So it stands on the Dock, not next to it.")
            HStack(alignment: .top, spacing: Tokens.space6) {
                ForEach([false, true], id: \.self) { edge in
                    VStack(spacing: Tokens.windowBorder) {
                        Room(cat: state.cat, frame: "idle", comparison: true, edge: edge)
                        Text(edge ? "Not now: bottom edge" : "Allowed: on the Dock")
                            .font(Tokens.font(Tokens.small)).foregroundStyle(Tokens.muted)
                    }
                }
            }
            Text("macOS asks for Accessibility and calls it controlling this computer. Night pet only reads where the Dock is.")
                .font(Tokens.font(Tokens.small)).foregroundStyle(Tokens.muted).fixedSize(horizontal: false, vertical: true)
            login
            footer {
                button("Not now", .notNow)
                button("Open Settings", .openSettings, primary: true)
            }
        }
    }

    private var peek: some View {
        let report = state.report.flatMap { report in
            report.actions > 0 || report.commits > 0 ? report : nil
        }
        return VStack(alignment: .leading, spacing: Tokens.space8) {
            heading("See what your AI did last night?", "Read only. Nothing leaves your Mac.")
            VStack(alignment: .leading, spacing: Tokens.space6) {
                if let report {
                    Text("While you slept: \(count(report.actions, "step", "steps")) in \(count(report.projects.count, "project", "projects"))")
                        .foregroundStyle(Tokens.primary)
                    ForEach(Array(report.projects.prefix(2).enumerated()), id: \.offset) { _, project in
                        Tokens.line.frame(height: Tokens.controlBorder)
                        HStack(spacing: Tokens.space8) {
                            Text(project.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(project.actions > 0 ? count(project.actions, "step", "steps")
                                 : count(project.commits.count, "commit", "commits"))
                                .fixedSize()
                        }
                    }
                } else {
                    Text("Nothing yet").foregroundStyle(Tokens.primary)
                }
            }
            .font(Tokens.font(Tokens.small))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Tokens.space8)
            .overlay { Rectangle().strokeBorder(Tokens.primary, lineWidth: Tokens.controlBorder) }
            footer {
                button("Not now", .notNow)
                if report != nil { button("Show me", .showReport, primary: true) }
            }
        }
    }

    var body: some View {
        VStack(spacing: .zero) {
            HStack(spacing: Geometry.titleDotGap) {
                ForEach(0..<3) { _ in
                    Circle().fill(Tokens.surface)
                        .overlay { Circle().strokeBorder(Tokens.muted, lineWidth: Tokens.controlBorder) }
                        .frame(width: Geometry.titleDot, height: Geometry.titleDot)
                }
                Spacer()
            }
            .padding(.horizontal, Tokens.space10)
            .frame(height: Geometry.titleBar + Tokens.windowBorder)
            .background(Tokens.line)
            .overlay(alignment: .bottom) { Tokens.onSurface.frame(height: Tokens.windowBorder) }
            .accessibilityHidden(true)

            Group {
                switch state.page {
                case .wake: wake
                case .pick: pick
                case .name: name
                case .dock: dock
                case .peek: peek
                }
            }
            .padding(.horizontal, Tokens.space16)
            .padding(.top, Tokens.space14)
            .padding(.bottom, Tokens.space16)
            .frame(width: Tokens.windowWidth)
        }
        .font(Tokens.font(Tokens.body))
        .foregroundStyle(Tokens.onSurface)
        .background(Tokens.surface)
        .padding(Tokens.windowBorder)
        .background(Tokens.onSurface)
        .background { Tokens.line.offset(x: Tokens.windowShadow, y: Tokens.windowShadow) }
        .padding([.trailing, .bottom], Tokens.windowShadow)
        .fixedSize(horizontal: true, vertical: true)
        .scaleEffect(state.leaving && !state.reduceMotion ? FirstLaunchMotion.windowScale : 1)
        .opacity(state.leaving ? 0 : 1)
        .animation(.easeOut(duration: FirstLaunchMotion.windowFade), value: state.leaving)
        .allowsHitTesting(!state.leaving)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: ContentSizeKey.self, value: proxy.size)
            }
        }
        .onPreferenceChange(ContentSizeKey.self, perform: resize)
    }
}

private struct PixelCheckbox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: Tokens.space6) {
                Rectangle().fill(configuration.isOn ? Tokens.primary : Tokens.surface)
                    .overlay { Rectangle().strokeBorder(Tokens.primary, lineWidth: Tokens.controlBorder) }
                    .overlay {
                        if configuration.isOn {
                            Path { p in
                                p.move(to: CGPoint(x: Tokens.space4, y: Tokens.space8))
                                p.addLine(to: CGPoint(x: Tokens.space6, y: Tokens.space10))
                                p.addLine(to: CGPoint(x: Tokens.space12, y: Tokens.space4))
                            }
                            .stroke(Tokens.surface, lineWidth: Tokens.controlBorder)
                        }
                    }
                    .frame(width: Tokens.space16, height: Tokens.space16)
                configuration.label
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

// A borderless accessory-app window still needs to become key for the Name field.
private final class OnboardingWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

enum FirstLaunchMotion {
    static let buttonPress = 0.120
    static let windowFade = 0.200
    static let fall = 0.340
    static let landing = 0.780
    static let bubble = 1.080
    static let hint = 1.500
    static let reducedCatFade = 0.300
    static let pressedScale: CGFloat = 0.93
    static let windowScale: CGFloat = 0.96
}

final class OnboardingController {
    private let state = OnboardingState()
    private var window: NSWindow?
    private var animationTimer: Timer?
    private var wakeTask: DispatchWorkItem?

    var onCatChange: (OnboardingCat) -> Void = { _ in }
    var onNameChange: (String) -> Void = { _ in }
    var onFinish: (String, Bool?, Bool?, CGRect) -> Void = { _, _, _, _ in }
    var onShowReport: (NightReport) -> Void = { _ in }

    var page: OnboardingState.Page { state.page }
    var isPeekVisible: Bool { page == .peek && window?.isVisible == true }

    func send(_ action: OnboardingAction) { handle(action) }
    func setLogin(_ enabled: Bool) { state.login = enabled }

    func centerTestWindow(on screen: NSScreen) {
        guard let window else { return }
        let frame = screen.frame
        window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2,
                                      y: frame.midY - window.frame.height / 2))
    }

    private func changePage(to page: OnboardingState.Page) {
        guard page != state.page else { return }
        state.page = page
        logPage()
    }

    private func logPage() {
        guard onboardingTestScenario != nil else { return }
        print("PAGE \(page)")
        fflush(stdout)
    }

    func start(cat: OnboardingCat, needsDockAsk: Bool) {
        state.cat = cat
        state.needsDockAsk = needsDockAsk
        present()
        logPage()
        animationTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
            guard let state = self?.state, state.page == .wake || (state.page == .pick && state.asleep) else { return }
            state.alternateSleepFrame.toggle()
        }
    }

    func showPeek(_ report: NightReport) {
        state.report = report
        changePage(to: .peek)
        state.finishingAction = nil
        present()
    }

    func dismiss() {
        wakeTask?.cancel()
        animationTimer?.invalidate()
        window?.orderOut(nil)
        window = nil
    }

    private func present() {
        let host = NSHostingView(rootView: OnboardingView(state: state, action: { [weak self] in
            self?.handle($0)
        }, resize: { [weak self] in
            self?.resize($0)
        }))
        let window = OnboardingWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
        window.title = "Night Pet Preview"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.contentView = host
        self.window = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func resize(_ size: CGSize) {
        guard let window, size.width > 0, size.height > 0, window.frame.size != size else { return }
        let frame = window.frame
        let bottom = window.screen?.visibleFrame.minY ?? frame.minY
        window.setFrame(CGRect(x: frame.minX, y: max(bottom, frame.maxY - size.height),
                               width: size.width, height: size.height), display: true)
    }

    private func finish(_ action: OnboardingAction, useEdge: Bool? = nil) {
        guard let window else { return }
        state.reduceMotion = onboardingShouldReduceMotion()
        state.finishingAction = action
        window.ignoresMouseEvents = true
        animationTimer?.invalidate()
        onFinish(state.trimmedName, action == .skip ? nil : state.login, useEdge, window.frame)
        DispatchQueue.main.asyncAfter(deadline: .now() + FirstLaunchMotion.windowFade) { [weak self] in
            self?.dismiss()
        }
    }

    private func handle(_ event: OnboardingAction) {
        guard !state.leaving else { return }
        switch event {
        case .wake:
            guard state.page == .wake, state.wakeFrame == nil else { return }
            state.wakeFrame = "yawn"
            let task = DispatchWorkItem { [weak self] in
                self?.state.wakeFrame = "happy"
                let task = DispatchWorkItem { [weak self] in self?.changePage(to: .pick) }
                self?.wakeTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: task)
            }
            wakeTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: task)
        case .skip:
            guard state.page == .wake, state.wakeFrame == nil else { return }
            state.cat = OnboardingCat(coat: coats.randomElement() ?? "orange",
                                      pattern: patterns.randomElement() ?? "socks")
            state.shuffle()
            onCatChange(state.cat)
            finish(.skip)
        case .advance:
            if state.page == .pick {
                state.shuffle()
                changePage(to: .name)
            } else if state.page == .name, !state.trimmedName.isEmpty {
                onNameChange(state.trimmedName)
                if state.needsDockAsk { changePage(to: .dock) }
                else { finish(.advance) }
            }
        case .notNow:
            if state.page == .dock { finish(.notNow, useEdge: true) }
            else if state.page == .peek { dismiss() }
        case .openSettings:
            guard state.page == .dock else { return }
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            finish(.openSettings, useEdge: false)
        case .showReport:
            guard let report = state.report else { return }
            dismiss()
            onShowReport(report)
        case .catChanged:
            onCatChange(state.cat)
        }
    }
}

@MainActor
func renderOnboarding(to directory: URL) throws {
    let files = FileManager.default
    try files.createDirectory(at: directory, withIntermediateDirectories: true)

    func write(_ filename: String, page: OnboardingState.Page,
               configure: (OnboardingState) -> Void = { _ in }) throws {
        let state = OnboardingState()
        state.snapshot = true
        state.page = page
        state.name = "Mochi"
        state.needsDockAsk = true
        configure(state)
        let renderer = ImageRenderer(content: OnboardingView(state: state))
        renderer.scale = Geometry.renderScale
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: filename])
        }
        try png.write(to: directory.appendingPathComponent(filename), options: .atomic)
        print("Wrote \(filename) (\(image.width) × \(image.height))")
    }

    try write("1-wake.png", page: .wake)
    try write("2-pick.png", page: .pick) {
        $0.cat = OnboardingCat(coat: "lavender", pattern: "tabby", size: .large)
    }
    try write("2-pick-asleep.png", page: .pick) { $0.asleep = true }
    try write("3-name.png", page: .name)
    try write("3-name-long.png", page: .name) { $0.name = "Marshmallow!" }
    try write("3-name-blank.png", page: .name) { $0.name = "" }
    try write("3-name-last.png", page: .name) { $0.needsDockAsk = false }
    try write("4-dock.png", page: .dock)
    let end = Date()
    let start = end.addingTimeInterval(-12 * 3600)
    // Fixed fixtures only for PNG rendering. The live peek always calls NightReader.
    try write("6-peek.png", page: .peek) {
        $0.report = NightReport(start: start, end: end, projects: [
            ProjectWork(name: "project one", path: "", actions: 12),
            ProjectWork(name: "project two", path: "", commits: ["Preview fixture"])
        ])
    }
    try write("6-peek-empty.png", page: .peek) {
        $0.report = NightReport(start: start, end: end, projects: [])
    }
}
