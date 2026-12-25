import SwiftUI
import AppKit
import ServiceManagement

@MainActor
final class UsageMonitor: ObservableObject {
    @Published var fiveHourUsed: Double? = nil
    @Published var sevenDayUsed: Double? = nil
    @Published var sonnetUsed: Double? = nil
    @Published var fiveHourReset: Date? = nil
    @Published var sevenDayReset: Date? = nil
    @Published var sonnetReset: Date? = nil
    @Published var lastUpdated: Date? = nil
    @Published var statusNote: String? = nil
    @Published var launchAtLogin: Bool = false {
        didSet {
            guard !isSyncingLoginItem else { return }
            applyLaunchAtLogin(launchAtLogin)
        }
    }

    @AppStorage("language") var language: String = (Locale.preferredLanguages.first?.hasPrefix("ja") == true ? "ja" : "en")
    @AppStorage("refreshMinutes") var refreshMinutes: Int = 5
    // "auto" / "light" / "dark"
    @AppStorage("menuBarColor") var menuBarColor: String = "auto"
    // "pie" / "sparkle" / "none"
    @AppStorage("iconStyle") var iconStyle: String = "pie"
    @AppStorage("showRemaining") var showRemaining: Bool = false
    @AppStorage("showDecimal") var showDecimal: Bool = false
    @AppStorage("showRowLabels") var showRowLabels: Bool = false

    var onVisualChange: (() -> Void)?

    private let jsonURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/menubar_limits.json")
    }()

    private var timer: Timer?
    private var lastModDate: Date? = nil
    private var isSyncingLoginItem: Bool = false

    init() {
        syncLaunchAtLoginState()
        reload(force: true)
        restartTimer()
    }

    func notifyVisualChange() {
        objectWillChange.send()
        onVisualChange?()
    }

    func restartTimer() {
        timer?.invalidate()
        let interval = TimeInterval(max(1, refreshMinutes) * 60)
        timer = Timer.scheduledTimer(withTimeInterval: min(5.0, interval), repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
    }

    private func poll() {
        let now = Date()
        let attrs = try? FileManager.default.attributesOfItem(atPath: jsonURL.path)
        let modDate = attrs?[.modificationDate] as? Date

        if modDate != lastModDate {
            reload(force: true)
            return
        }

        if let last = lastUpdated, now.timeIntervalSince(last) >= TimeInterval(max(1, refreshMinutes) * 60) {
            reload(force: true)
            return
        }

        var changed = false
        if let r5 = fiveHourReset, now >= r5, fiveHourUsed != 0.0 {
            fiveHourUsed = 0.0
            changed = true
        }
        if let r7 = sevenDayReset, now >= r7, sevenDayUsed != 0.0 {
            sevenDayUsed = 0.0
            changed = true
        }
        if let rs = sonnetReset, now >= rs, sonnetUsed != 0.0 {
            sonnetUsed = 0.0
            changed = true
        }
        if changed {
            onVisualChange?()
        }
    }

    func syncLaunchAtLoginState() {
        isSyncingLoginItem = true
        defer { isSyncingLoginItem = false }
        if #available(macOS 13.0, *) {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                statusNote = nil
            } catch {
                statusNote = (language == "ja")
                    ? "ログイン項目設定エラー: \(error.localizedDescription)"
                    : "Login item error: \(error.localizedDescription)"
                syncLaunchAtLoginState()
            }
        }
    }

    func displayValue(used: Double?) -> Double? {
        guard let used = used else { return nil }
        return showRemaining ? max(0.0, 100.0 - used) : min(100.0, max(0.0, used))
    }

    func formatPercent(used: Double?) -> String {
        guard let val = displayValue(used: used) else { return "--%" }
        return showDecimal ? String(format: "%.1f%%", val) : String(format: "%.0f%%", val)
    }

    private static func toDouble(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func toDate(_ any: Any?) -> Date? {
        if let ts = toDouble(any), ts > 0 {
            let sec = ts > 10_000_000_000 ? ts / 1000.0 : ts
            return Date(timeIntervalSince1970: sec)
        }
        if let s = any as? String {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return iso.date(from: s) ?? ISO8601DateFormatter().date(from: s)
        }
        return nil
    }

    func reload(force: Bool) {
        let now = Date()
        let fm = FileManager.default

        guard fm.fileExists(atPath: jsonURL.path) else {
            statusNote = (language == "ja")
                ? "statusLineのJSON待機中 (~/.claude/menubar_limits.json)"
                : "Waiting for statusLine JSON (~/.claude/menubar_limits.json)"
            onVisualChange?()
            return
        }

        let attrs = try? fm.attributesOfItem(atPath: jsonURL.path)
        let modDate = attrs?[.modificationDate] as? Date

        if force || modDate != lastModDate {
            do {
                let data = try Data(contentsOf: jsonURL)
                guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    statusNote = (language == "ja") ? "JSON形式が不正です" : "Invalid JSON format"
                    return
                }

                if dict["h5"] != nil || dict["d7"] != nil {
                    if let v = Self.toDouble(dict["h5"]) { fiveHourUsed = v }
                    if let v = Self.toDouble(dict["d7"]) { sevenDayUsed = v }
                    if let d = Self.toDate(dict["h5_reset"]) { fiveHourReset = d }
                    if let d = Self.toDate(dict["d7_reset"]) { sevenDayReset = d }
                    if let v = Self.toDouble(dict["sonnet"]) { sonnetUsed = v }
                    if let d = Self.toDate(dict["sonnet_reset"]) { sonnetReset = d }
                } else if let rl = dict["rate_limits"] as? [String: Any] {
                    if let w5 = rl["five_hour"] as? [String: Any] {
                        if let v = Self.toDouble(w5["used_percentage"]) { fiveHourUsed = v }
                        if let d = Self.toDate(w5["resets_at"]) { fiveHourReset = d }
                    }
                    if let w7 = rl["seven_day"] as? [String: Any] {
                        if let v = Self.toDouble(w7["used_percentage"]) { sevenDayUsed = v }
                        if let d = Self.toDate(w7["resets_at"]) { sevenDayReset = d }
                    }
                    if let ws = (rl["seven_day_sonnet"] ?? rl["sonnet"]) as? [String: Any] {
                        if let v = Self.toDouble(ws["used_percentage"]) { sonnetUsed = v }
                        if let d = Self.toDate(ws["resets_at"]) { sonnetReset = d }
                    }
                } else {
                    statusNote = (language == "ja") ? "JSONに rate_limits がありません" : "Missing rate_limits in JSON"
                    return
                }

                lastModDate = modDate
                lastUpdated = modDate ?? now
                statusNote = nil
            } catch {
                statusNote = (language == "ja")
                    ? "読込エラー: \(error.localizedDescription)"
                    : "Read error: \(error.localizedDescription)"
            }
        }

        if let r5 = fiveHourReset, now >= r5 { fiveHourUsed = 0.0 }
        if let r7 = sevenDayReset, now >= r7 { sevenDayUsed = 0.0 }
        if let rs = sonnetReset, now >= rs { sonnetUsed = 0.0 }
        onVisualChange?()
    }
}

/// 使用率に応じたゲージの色。「残り%」表示のときも使用率で判定する。
enum GaugeColor {
    private static let warningPercent = 80.0
    private static let criticalPercent = 90.0

    private static let green = NSColor(srgbRed: 0.22, green: 0.66, blue: 0.42, alpha: 1.0)
    private static let orange = NSColor(srgbRed: 0.96, green: 0.60, blue: 0.20, alpha: 1.0)
    private static let red = NSColor(srgbRed: 0.90, green: 0.26, blue: 0.24, alpha: 1.0)

    static func forUsage(_ used: Double?) -> NSColor {
        let used = used ?? 0.0
        if used >= criticalPercent { return red }
        if used >= warningPercent { return orange }
        return green
    }
}

final class StatusItemContentView: NSView {
    unowned let monitor: UsageMonitor

    init(monitor: UsageMonitor) {
        self.monitor = monitor
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    func requiredWidth() -> CGFloat {
        let topText = (monitor.showRowLabels ? "5h " : "") + monitor.formatPercent(used: monitor.fiveHourUsed)
        let bottomText = (monitor.showRowLabels ? "7d " : "") + monitor.formatPercent(used: monitor.sevenDayUsed)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let topW = (topText as NSString).size(withAttributes: attrs).width
        let botW = (bottomText as NSString).size(withAttributes: attrs).width
        let textWidth = ceil(max(topW, botW))

        let hasIcon = (monitor.iconStyle != "none")
        let iconSize: CGFloat = 16.0
        let spacing: CGFloat = hasIcon ? 4.5 : 0.0
        let horizontalPad: CGFloat = 8.0
        return horizontalPad + (hasIcon ? iconSize + spacing : 0.0) + textWidth
    }

    override func draw(_ dirtyRect: NSRect) {
        let topText = (monitor.showRowLabels ? "5h " : "") + monitor.formatPercent(used: monitor.fiveHourUsed)
        let bottomText = (monitor.showRowLabels ? "7d " : "") + monitor.formatPercent(used: monitor.sevenDayUsed)

        let primaryColor: NSColor
        let trackColor: NSColor
        switch monitor.menuBarColor {
        case "light":
            primaryColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            trackColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.28)
        case "dark":
            primaryColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
            trackColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22)
        default:
            primaryColor = NSColor.labelColor
            trackColor = NSColor.labelColor.withAlphaComponent(0.26)
        }

        let h5Color = GaugeColor.forUsage(monitor.fiveHourUsed)
        let d7Color = GaugeColor.forUsage(monitor.sevenDayUsed)

        let font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: primaryColor
        ]

        let topSize = (topText as NSString).size(withAttributes: attrs)
        let bottomSize = (bottomText as NSString).size(withAttributes: attrs)
        let textWidth = ceil(max(topSize.width, bottomSize.width))

        let hasIcon = (monitor.iconStyle != "none")
        let iconSize: CGFloat = 16.0
        let spacing: CGFloat = hasIcon ? 4.5 : 0.0
        let startX: CGFloat = 4.0
        let height = bounds.height

        if hasIcon {
            let iconRect = NSRect(x: startX, y: (height - iconSize) / 2.0, width: iconSize, height: iconSize)
            let center = NSPoint(x: iconRect.midX, y: iconRect.midY)

            if monitor.iconStyle == "pie" {
                trackColor.setFill()
                NSBezierPath(ovalIn: iconRect).fill()

                let h5Frac = min(1.0, max(0.0, (monitor.fiveHourUsed ?? 0.0) / 100.0))
                if h5Frac > 0.001 {
                    // 外周リング（内縁の半径4.6）と同じ色でも見分けられるよう隙間を空ける
                    let pieRadius: CGFloat = 3.6
                    let piePath = NSBezierPath()
                    piePath.move(to: center)
                    piePath.appendArc(
                        withCenter: center,
                        radius: pieRadius,
                        startAngle: 90.0,
                        endAngle: 90.0 - CGFloat(h5Frac * 360.0),
                        clockwise: true
                    )
                    piePath.close()
                    h5Color.setFill()
                    piePath.fill()
                }

                let d7Frac = min(1.0, max(0.0, (monitor.sevenDayUsed ?? 0.0) / 100.0))
                if d7Frac > 0.001 {
                    let lineWidth: CGFloat = 3.4
                    let ringRadius = (iconSize - lineWidth) / 2.0
                    let ringPath = NSBezierPath()
                    ringPath.appendArc(
                        withCenter: center,
                        radius: ringRadius,
                        startAngle: 90.0,
                        endAngle: 90.0 - CGFloat(d7Frac * 360.0),
                        clockwise: true
                    )
                    ringPath.lineWidth = lineWidth
                    ringPath.lineCapStyle = .round
                    d7Color.setStroke()
                    ringPath.stroke()
                }
            } else {
                let innerR: CGFloat = 2.0
                let outerR: CGFloat = iconSize / 2.0 - 0.5
                let spokes = 10
                primaryColor.setStroke()
                for i in 0..<spokes {
                    let angle = (CGFloat(i) / CGFloat(spokes)) * (.pi * 2.0) + 0.15
                    let p1 = NSPoint(x: center.x + cos(angle) * innerR, y: center.y + sin(angle) * innerR)
                    let p2 = NSPoint(x: center.x + cos(angle) * outerR, y: center.y + sin(angle) * outerR)
                    let line = NSBezierPath()
                    line.lineWidth = 1.45
                    line.lineCapStyle = .round
                    line.move(to: p1)
                    line.line(to: p2)
                    line.stroke()
                }
            }
        }

        let textX = startX + (hasIcon ? (iconSize + spacing) : 0.0)
        let topDrawX = textX + (textWidth - topSize.width)
        let bottomDrawX = textX + (textWidth - bottomSize.width)

        let centerY = height / 2.0
        (topText as NSString).draw(at: NSPoint(x: topDrawX, y: centerY - 0.5), withAttributes: attrs)
        (bottomText as NSString).draw(at: NSPoint(x: bottomDrawX, y: centerY - 10.5), withAttributes: attrs)
    }
}

struct UsageMeterRow: View {
    let title: String
    let usedPercent: Double?
    let formattedPercent: String
    let resetDate: Date?
    let isJA: Bool

    private var barColor: Color { Color(nsColor: GaugeColor.forUsage(usedPercent)) }

    private static let absDateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d h:mma"
        return f
    }()

    // 例: 01/01 am09:00
    private static let absDateFmtJA: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        f.dateFormat = "MM/dd ahh:mm"
        return f
    }()

    private var resetText: String {
        guard let r = resetDate else {
            return isJA ? "リセット時刻 未取得" : "Resets --"
        }
        let diff = max(0, Int(r.timeIntervalSinceNow))
        let hours = diff / 3600
        let mins = (diff % 3600) / 60
        if isJA {
            if hours < 24 {
                return "あと \(hours)時間\(mins)分でリセット"
            } else {
                return "リセット: \(Self.absDateFmtJA.string(from: r))"
            }
        } else {
            if hours < 24 {
                return "Resets \(hours)h \(mins)m"
            } else {
                return "Resets \(Self.absDateFmt.string(from: r))"
            }
        }
    }

    private var fraction: Double {
        guard let u = usedPercent else { return 0.0 }
        return min(1.0, max(0.0, u / 100.0))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Text(formattedPercent)
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(barColor)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .frame(height: 6)
                    Capsule()
                        .fill(barColor)
                        .frame(width: geo.size.width * fraction, height: 6)
                }
            }
            .frame(height: 6)

            Text(resetText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

struct UsagePopoverView: View {
    @ObservedObject var monitor: UsageMonitor

    private var isJA: Bool { monitor.language == "ja" }
    private let controlWidth: CGFloat = 132

    private static let updatedFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("cc-limit-bar")
                .font(.system(size: 16, weight: .bold))

            UsageMeterRow(
                title: isJA ? "5時間セッション" : "5-Hour Session",
                usedPercent: monitor.fiveHourUsed,
                formattedPercent: monitor.formatPercent(used: monitor.fiveHourUsed),
                resetDate: monitor.fiveHourReset,
                isJA: isJA
            )

            UsageMeterRow(
                title: isJA ? "1週間枠" : "7-Day Weekly",
                usedPercent: monitor.sevenDayUsed,
                formattedPercent: monitor.formatPercent(used: monitor.sevenDayUsed),
                resetDate: monitor.sevenDayReset,
                isJA: isJA
            )

            if monitor.sonnetUsed != nil {
                UsageMeterRow(
                    title: isJA ? "1週間 Sonnet枠" : "7-Day Sonnet",
                    usedPercent: monitor.sonnetUsed,
                    formattedPercent: monitor.formatPercent(used: monitor.sonnetUsed),
                    resetDate: monitor.sonnetReset,
                    isJA: isJA
                )
            }

            if let note = monitor.statusNote {
                Text(note)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(isJA ? "表示言語" : "Language")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Picker("", selection: $monitor.language) {
                        Text("日本語").tag("ja")
                        Text("English").tag("en")
                    }
                    .labelsHidden()
                    .frame(width: controlWidth, alignment: .trailing)
                }

                HStack {
                    Text(isJA ? "更新間隔" : "Refresh")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Picker("", selection: $monitor.refreshMinutes) {
                        Text(isJA ? "1分" : "1 min").tag(1)
                        Text(isJA ? "3分" : "3 min").tag(3)
                        Text(isJA ? "5分" : "5 min").tag(5)
                        Text(isJA ? "15分" : "15 min").tag(15)
                    }
                    .labelsHidden()
                    .frame(width: controlWidth, alignment: .trailing)
                    .onChange(of: monitor.refreshMinutes) {
                        monitor.restartTimer()
                    }
                }

                HStack {
                    Text(isJA ? "アイコン" : "Icon")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Picker("", selection: $monitor.iconStyle) {
                        Text(isJA ? "円グラフ" : "Pie Chart").tag("pie")
                        Text(isJA ? "スパークル" : "Sparkle").tag("sparkle")
                        Text(isJA ? "非表示" : "Hidden").tag("none")
                    }
                    .labelsHidden()
                    .frame(width: controlWidth, alignment: .trailing)
                    .onChange(of: monitor.iconStyle) {
                        monitor.notifyVisualChange()
                    }
                }

                HStack {
                    Text(isJA ? "バーの配色" : "Menu Bar Color")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Picker("", selection: $monitor.menuBarColor) {
                        Text("Auto").tag("auto")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    .labelsHidden()
                    .frame(width: controlWidth, alignment: .trailing)
                    .onChange(of: monitor.menuBarColor) {
                        monitor.notifyVisualChange()
                    }
                }

                HStack {
                    Text(isJA ? "ログイン時に起動" : "Launch at Login")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Toggle("", isOn: $monitor.launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .fixedSize()
                }

                HStack(spacing: 12) {
                    Toggle(isJA ? "残り%" : "Remaining %", isOn: $monitor.showRemaining)
                        .toggleStyle(.checkbox)
                        .fixedSize()
                    Toggle(isJA ? "小数表示" : "Decimal", isOn: $monitor.showDecimal)
                        .toggleStyle(.checkbox)
                        .fixedSize()
                    Toggle("5h/7d", isOn: $monitor.showRowLabels)
                        .toggleStyle(.checkbox)
                        .fixedSize()
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .onChange(of: monitor.showRemaining) { monitor.notifyVisualChange() }
                .onChange(of: monitor.showDecimal) { monitor.notifyVisualChange() }
                .onChange(of: monitor.showRowLabels) { monitor.notifyVisualChange() }
            }

            Divider()

            HStack(spacing: 12) {
            Button {
                monitor.reload(force: true)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                    Text(monitor.lastUpdated.map { (isJA ? "更新 " : "Updated ") + Self.updatedFmt.string(from: $0) } ?? (isJA ? "更新 --:--" : "Updated --:--"))
                        .font(.system(size: 12).monospacedDigit())
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(isJA ? "今すぐ更新" : "Refresh now")

            Spacer()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "power")
                        .font(.system(size: 11, weight: .medium))
                    Text(isJA ? "終了" : "Quit")
                        .font(.system(size: 13))
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        }
        .padding(16)
        .frame(width: 320)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var contentView: StatusItemContentView!
    private var popover: NSPopover!
    private var eventMonitor: Any?
    private let monitor = UsageMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        contentView = StatusItemContentView(monitor: monitor)

        if let button = statusItem.button {
            button.action = #selector(togglePopover(_:))
            button.target = self
            contentView.autoresizingMask = [.width, .height]
            button.addSubview(contentView)
        }

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = NSHostingController(rootView: UsagePopoverView(monitor: monitor))
        popover = pop

        monitor.onVisualChange = { [weak self] in
            self?.refreshStatusButton()
        }
        refreshStatusButton()
    }

    func refreshStatusButton() {
        guard let button = statusItem.button else { return }
        let width = contentView.requiredWidth()
        statusItem.length = width
        contentView.frame = NSRect(x: 0, y: 0, width: width, height: button.bounds.height > 0 ? button.bounds.height : 22)
        contentView.needsDisplay = true
    }

    @objc func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
            stopEventMonitor()
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            startEventMonitor()
        }
    }

    private func startEventMonitor() {
        stopEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            guard let self = self, self.popover.isShown else { return }
            self.popover.performClose(nil)
            self.stopEventMonitor()
        }
    }

    private func stopEventMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}

@main
struct CCLimitBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}