import Foundation
import AppKit

enum VeilGlyphStyle: String, CaseIterable, Identifiable {
    case chevron
    case dot
    case line
    case crescent

    var id: String { rawValue }

    var labelKey: String {
        switch self {
        case .chevron: return "glyph.chevron"
        case .dot: return "glyph.dot"
        case .line: return "glyph.line"
        case .crescent: return "glyph.crescent"
        }
    }

    func symbolName(isCollapsed: Bool) -> String {
        switch self {
        case .chevron: return isCollapsed ? "chevron.left" : "chevron.right"
        case .dot: return isCollapsed ? "circle.fill" : "circle"
        case .line: return isCollapsed ? "line.diagonal" : "ellipsis"
        case .crescent: return isCollapsed ? "circle.lefthalf.filled" : "circle.righthalf.filled"
        }
    }

    var previewGlyph: String {
        switch self {
        case .chevron: return "‹ ›"
        case .dot: return "•"
        case .line: return "│"
        case .crescent: return "◐"
        }
    }
}

enum AutoCollapseOption: Int, CaseIterable, Identifiable {
    case off = 0
    case sec5 = 5
    case sec10 = 10
    case sec20 = 20

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off: return L("auto.off")
        case .sec5: return "5s"
        case .sec10: return "10s"
        case .sec20: return "20s"
        }
    }
}

/// Core menu bar controller for Veil.
/// Uses two standard AppKit NSStatusItems (zero Screen Recording, zero Accessibility permissions):
/// - `toggleItem` (right): always visible toggle button separating favorites (right) from hidden icons (left)
/// - `separatorItem` (left): expands to 10,000pt when collapsed (hiding all icons to its left),
///   shrinks to a subtle hairline divider when expanded so users can easily ⌘-drag icons between zones.
final class VeilController: ObservableObject {
    private let defaults = UserDefaults.standard
    private let kAutoCollapse = "veil.autoCollapseSeconds"
    private let kCollapseOnAppSwitch = "veil.collapseOnAppSwitch"
    private let kHoverToExpand = "veil.hoverToExpand"
    private let kExpandOnExternal = "veil.expandOnExternalDisplay"
    private let kGlyphStyle = "veil.glyphStyle"
    private let kHasSeenOnboarding = "veil.hasSeenOnboarding"

    private let launchAgentLabel = "com.ashenray.veil"
    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    @Published private(set) var isCollapsed: Bool = false
    @Published private(set) var isPresentationMode: Bool = false
    @Published private(set) var isOrderInverted: Bool = false
    @Published private(set) var isExternalDisplayConnected: Bool = false
    @Published private(set) var hiddenZoneCount: Int = 0
    @Published private(set) var visibleZoneCount: Int = 0
    @Published var launchAtLogin: Bool = false

    @Published var autoCollapse: AutoCollapseOption = .sec10 {
        didSet {
            guard isInitialized else { return }
            defaults.set(autoCollapse.rawValue, forKey: kAutoCollapse)
            if !isCollapsed {
                scheduleAutoCollapseIfNeeded()
            }
        }
    }

    @Published var collapseOnAppSwitch: Bool = true {
        didSet {
            guard isInitialized else { return }
            defaults.set(collapseOnAppSwitch, forKey: kCollapseOnAppSwitch)
        }
    }

    @Published var hoverToExpand: Bool = false {
        didSet {
            guard isInitialized else { return }
            defaults.set(hoverToExpand, forKey: kHoverToExpand)
        }
    }

    @Published var expandOnExternalDisplay: Bool = true {
        didSet {
            guard isInitialized else { return }
            defaults.set(expandOnExternalDisplay, forKey: kExpandOnExternal)
            evaluateDisplayAwareState(force: true)
        }
    }

    @Published var glyphStyle: VeilGlyphStyle = .chevron {
        didSet {
            guard isInitialized else { return }
            defaults.set(glyphStyle.rawValue, forKey: kGlyphStyle)
            updateStatusBarVisuals()
        }
    }

    private(set) var toggleItem: NSStatusItem!
    private(set) var separatorItem: NSStatusItem!

    private var isInitialized: Bool = false
    private var autoCollapseTimer: Timer?
    private var appSwitchCollapseWorkItem: DispatchWorkItem?
    private var hoverWorkItem: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var systemWakeObserver: NSObjectProtocol?
    private var appActivateObserver: NSObjectProtocol?
    private var isPopoverOpen: Bool = false
    private var stateBeforePresentationWasCollapsed: Bool = false
    private var lastUserExpandAt: Date = .distantPast
    private var expandVerifyWorkItem: DispatchWorkItem?

    var onTogglePopoverRequested: (() -> Void)?
    var onSeparatorRecreated: ((NSStatusItem) -> Void)?

    // Bounded dynamically to the widest connected display (+240pt) instead of 10,000pt so macOS 26
    // Control Center never hits its ~5016pt internal clamp or gets stuck after sleep / unplug.
    private let expandedSeparatorLength: CGFloat = 12
    private let toggleItemLength: CGFloat = 14

    private var collapsedSeparatorLength: CGFloat {
        let widest = NSScreen.screens.map { $0.frame.width }.max() ?? 1728
        return min(3840, max(1800, widest + 240))
    }

    init(headlessPreview: Bool = false) {
        loadPreferences()
        launchAtLogin = FileManager.default.fileExists(atPath: launchAgentURL.path)
        if headlessPreview {
            isInitialized = true
            isExternalDisplayConnected = true
            isCollapsed = true
            return
        }
        setupStatusItems()
        isInitialized = true
        observeScreenAndWakeChanges()
        refreshZoneCounts()

        // Wait briefly for WindowServer to lay out both items before checking order / applying initial state
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self = self else { return }
            self.refreshDisplayPresence()
            self.checkItemOrder()
            self.refreshZoneCounts()

            if self.expandOnExternalDisplay && self.isExternalDisplayConnected {
                self.expand(userInitiated: false)
            } else if self.defaults.bool(forKey: self.kHasSeenOnboarding) {
                self.collapse()
            } else {
                // First launch: stay expanded so the user immediately sees the divider and can ⌘-drag favorites!
                self.expand(userInitiated: false)
            }
        }
    }

    deinit {
        cleanup()
    }

    var shouldShowOnboardingOnFirstLaunch: Bool {
        !defaults.bool(forKey: kHasSeenOnboarding)
    }

    func markOnboardingSeen() {
        defaults.set(true, forKey: kHasSeenOnboarding)
    }

    func setPopoverOpen(_ open: Bool) {
        isPopoverOpen = open
        if open {
            autoCollapseTimer?.invalidate()
            checkItemOrder()
            refreshZoneCounts()
        } else if !isCollapsed {
            scheduleAutoCollapseIfNeeded()
        }
    }

    private func loadPreferences() {
        if defaults.object(forKey: kAutoCollapse) != nil {
            let raw = defaults.integer(forKey: kAutoCollapse)
            autoCollapse = AutoCollapseOption(rawValue: raw) ?? .sec10
        } else {
            autoCollapse = .sec10
        }
        if defaults.object(forKey: kCollapseOnAppSwitch) != nil {
            collapseOnAppSwitch = defaults.bool(forKey: kCollapseOnAppSwitch)
        } else {
            collapseOnAppSwitch = true
        }
        hoverToExpand = defaults.bool(forKey: kHoverToExpand)
        if defaults.object(forKey: kExpandOnExternal) != nil {
            expandOnExternalDisplay = defaults.bool(forKey: kExpandOnExternal)
        } else {
            expandOnExternalDisplay = true
        }
        if let rawStyle = defaults.string(forKey: kGlyphStyle),
           let parsed = VeilGlyphStyle(rawValue: rawStyle) {
            glyphStyle = parsed
        }
    }

    private func setupStatusItems() {
        // Order matters: AppKit places newly created items to the LEFT of existing items.
        // 1. Create toggleItem FIRST (sits on the RIGHT, next to favorite icons).
        toggleItem = NSStatusBar.system.statusItem(withLength: toggleItemLength)
        toggleItem.autosaveName = "com.ashenray.veil.toggle"

        // 2. Create separatorItem SECOND (sits IMMEDIATELY TO THE LEFT of toggleItem).
        separatorItem = NSStatusBar.system.statusItem(withLength: expandedSeparatorLength)
        separatorItem.autosaveName = "com.ashenray.veil.separator"

        updateStatusBarVisuals()
    }

    func updateStatusBarVisuals() {
        if let toggleBtn = toggleItem?.button {
            let sym = isPresentationMode ? "circle.fill" : glyphStyle.symbolName(isCollapsed: isCollapsed)
            let ptSize: CGFloat = isPresentationMode ? 5.5 : (glyphStyle == .dot ? 8.5 : 11.5)
            let config = NSImage.SymbolConfiguration(pointSize: ptSize, weight: .semibold)
            let img = NSImage(systemSymbolName: sym, accessibilityDescription: "Veil")?.withSymbolConfiguration(config)
            img?.isTemplate = true
            toggleBtn.image = img
            toggleBtn.title = ""
            toggleBtn.alphaValue = isPresentationMode ? 0.24 : 1.0
            if isPresentationMode {
                toggleBtn.toolTip = L("status.tooltip.presentation")
            } else {
                toggleBtn.toolTip = isCollapsed ? L("status.tooltip.collapsed") : L("status.tooltip.expanded")
            }
        }

        if let sepBtn = separatorItem?.button {
            if isCollapsed {
                sepBtn.image = nil
                sepBtn.title = ""
                sepBtn.toolTip = nil
            } else {
                // Subtle hairline divider visible while expanded so users clearly see the hidden/visible boundary
                let dividerImg = makeHairlineDividerImage()
                sepBtn.image = dividerImg
                sepBtn.title = ""
                sepBtn.toolTip = L("separator.tooltip")
            }
        }
    }

    private func makeHairlineDividerImage() -> NSImage {
        let size = NSSize(width: 6, height: 14)
        let img = NSImage(size: size)
        img.lockFocus()
        let rect = NSRect(x: 2.5, y: 1.5, width: 1.0, height: 11.0)
        let path = NSBezierPath(roundedRect: rect, xRadius: 0.5, yRadius: 0.5)
        NSColor.black.withAlphaComponent(0.38).setFill()
        path.fill()
        img.unlockFocus()
        img.isTemplate = true
        return img
    }

    /// Checks whether `separatorItem` is safely positioned to the LEFT of `toggleItem`.
    /// Prevents the classic menu-bar-hider bug of swallowing right-side favorite icons!
    @discardableResult
    func checkItemOrder() -> Bool {
        guard let tFrame = toggleItem?.button?.window?.frame,
              let sFrame = separatorItem?.button?.window?.frame,
              tFrame.width > 0, sFrame.width > 0 else {
            isOrderInverted = false
            return true
        }

        // Only evaluate inversion while expanded (while collapsed, separator is intentionally huge & off-screen left)
        if !isCollapsed {
            let inverted = sFrame.minX >= tFrame.maxX - 2.0
            if isOrderInverted != inverted {
                isOrderInverted = inverted
            }
            return !inverted
        }
        return !isOrderInverted
    }

    func toggle() {
        markOnboardingSeen()
        if isPresentationMode {
            // Leaving Presentation Mode gently restores expanded icons
            setPresentationMode(false)
            expand(userInitiated: true)
            return
        }
        if isCollapsed {
            expand(userInitiated: true)
        } else {
            collapse()
        }
    }

    func togglePresentationMode() {
        setPresentationMode(!isPresentationMode)
    }

    func setPresentationMode(_ enable: Bool) {
        markOnboardingSeen()
        if enable {
            if !isPresentationMode {
                stateBeforePresentationWasCollapsed = isCollapsed
            }
            if !isCollapsed && !checkItemOrder() {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                onTogglePopoverRequested?()
                return
            }
            isPresentationMode = true
            autoCollapseTimer?.invalidate()
            appSwitchCollapseWorkItem?.cancel()
            hoverWorkItem?.cancel()
            isCollapsed = true
            separatorItem?.length = collapsedSeparatorLength
            updateStatusBarVisuals()
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        } else {
            isPresentationMode = false
            if stateBeforePresentationWasCollapsed && !(expandOnExternalDisplay && isExternalDisplayConnected) {
                isCollapsed = true
                separatorItem?.length = collapsedSeparatorLength
            } else {
                isCollapsed = false
                separatorItem?.isVisible = true
                separatorItem?.length = expandedSeparatorLength
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                    self?.recoverSeparatorIfStuck(allowRecreate: false)
                }
                scheduleAutoCollapseIfNeeded()
            }
            updateStatusBarVisuals()
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
    }

    func handleScroll(expand shouldExpand: Bool) {
        guard !isPresentationMode else { return }
        markOnboardingSeen()
        if shouldExpand && isCollapsed {
            expand(userInitiated: true)
        } else if !shouldExpand && !isCollapsed {
            collapse()
        }
    }

    func openSystemMenuBarSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.dock"
        ]
        for s in urls {
            if let u = URL(string: s), NSWorkspace.shared.open(u) {
                return
            }
        }
    }

    func collapse() {
        autoCollapseTimer?.invalidate()
        hoverWorkItem?.cancel()

        // Guard against inverted divider order so favorite icons on the right are NEVER swallowed!
        if !isCollapsed {
            let safe = checkItemOrder()
            if !safe {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                onTogglePopoverRequested?()
                return
            }
        }

        isCollapsed = true
        expandVerifyWorkItem?.cancel()
        separatorItem?.isVisible = true
        separatorItem?.length = collapsedSeparatorLength
        updateStatusBarVisuals()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.refreshZoneCounts()
        }
    }

    func expand(userInitiated: Bool) {
        autoCollapseTimer?.invalidate()
        appSwitchCollapseWorkItem?.cancel()
        hoverWorkItem?.cancel()
        expandVerifyWorkItem?.cancel()

        isCollapsed = false
        if userInitiated {
            lastUserExpandAt = Date()
        }
        separatorItem?.isVisible = true
        separatorItem?.length = expandedSeparatorLength
        updateStatusBarVisuals()
        separatorItem?.button?.needsLayout = true
        separatorItem?.button?.needsDisplay = true

        if userInitiated {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }

        // Self-healing verification for macOS 26 Tahoe Control Center:
        // After display unplug or sleep/wake, Control Center can occasionally drop an in-place
        // NSStatusItem.length shrink from a wide spacer, leaving the left side blank even though
        // the toggle glyph flipped. Detect stuck width/offscreen frame and force a clean relayout.
        let verify = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isCollapsed else { return }
            self.recoverSeparatorIfStuck(allowRecreate: false)
            self.checkItemOrder()
            self.refreshZoneCounts()
            if userInitiated {
                self.scheduleAutoCollapseIfNeeded()
            }
        }
        expandVerifyWorkItem = verify
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: verify)
    }

    /// Detects if macOS Control Center left `separatorItem` stuck wide or off-screen after expand,
    /// and recovers via `isVisible` cycling (and full status-item recreation as a final fallback).
    private func recoverSeparatorIfStuck(allowRecreate: Bool) {
        guard !isCollapsed else { return }
        let sFrame = separatorItem?.button?.window?.frame ?? .zero
        let tFrame = toggleItem?.button?.window?.frame ?? .zero
        let widthStuck = sFrame.width > 60.0 || sFrame.width <= 0.5
        let farOffscreen = tFrame.width > 0 && abs(sFrame.maxX - tFrame.minX) > 400.0
        guard widthStuck || farOffscreen else { return }

        if !allowRecreate {
            // Stage 1: Cycle isVisible so Control Center tears down and re-lays out the slot at 12pt
            separatorItem?.isVisible = false
            separatorItem?.length = expandedSeparatorLength
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self = self, !self.isCollapsed else { return }
                self.separatorItem?.length = self.expandedSeparatorLength
                self.separatorItem?.isVisible = true
                self.updateStatusBarVisuals()
                self.separatorItem?.button?.needsLayout = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
                    self?.recoverSeparatorIfStuck(allowRecreate: true)
                }
            }
        } else {
            // Stage 2: Recreate separatorItem preserving its autosaveName slot
            if let old = separatorItem {
                NSStatusBar.system.removeStatusItem(old)
            }
            let fresh = NSStatusBar.system.statusItem(withLength: expandedSeparatorLength)
            fresh.autosaveName = "com.ashenray.veil.separator"
            separatorItem = fresh
            updateStatusBarVisuals()
            onSeparatorRecreated?(fresh)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.checkItemOrder()
                self?.refreshZoneCounts()
            }
        }
    }

    func handleHoverEntered() {
        guard hoverToExpand, !isPresentationMode, isCollapsed, !isPopoverOpen else { return }
        hoverWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isCollapsed else { return }
            self.expand(userInitiated: true)
        }
        hoverWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    func handleHoverExited() {
        hoverWorkItem?.cancel()
    }

    private func scheduleAutoCollapseIfNeeded() {
        autoCollapseTimer?.invalidate()
        guard autoCollapse != .off else { return }
        // Don't auto-collapse when external display auto-expand is active and an external display is connected
        if expandOnExternalDisplay && isExternalDisplayConnected {
            return
        }

        let interval = TimeInterval(autoCollapse.rawValue)
        autoCollapseTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self = self, !self.isCollapsed else { return }
            // Keep expanded while settings popover is open or while user's cursor is still up in the menu bar!
            if self.isPopoverOpen || self.isCursorInMenuBar() {
                self.scheduleAutoCollapseIfNeeded()
                return
            }
            self.collapse()
        }
    }

    private func isCursorInMenuBar() -> Bool {
        let loc = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            let menuTop = screen.frame.maxY
            let menuBottom = screen.frame.maxY - 46.0
            if loc.x >= screen.frame.minX && loc.x <= screen.frame.maxX &&
               loc.y >= menuBottom && loc.y <= menuTop {
                return true
            }
        }
        return false
    }

    private func observeScreenAndWakeChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self?.evaluateDisplayAwareState(force: false)
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self?.evaluateDisplayAwareState(force: false)
            }
        }

        systemWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self?.evaluateDisplayAwareState(force: false)
            }
        }

        // Zero-permission auto-collapse when switching back to a work window!
        appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self else { return }
            guard self.collapseOnAppSwitch,
                  !self.isCollapsed,
                  !self.isPresentationMode,
                  !self.isPopoverOpen else { return }
            if self.expandOnExternalDisplay && self.isExternalDisplayConnected { return }
            // Ignore activations happening within 0.8s of clicking expand (e.g. clicking a hidden app's menu icon)
            if Date().timeIntervalSince(self.lastUserExpandAt) < 0.8 { return }
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == Bundle.main.bundleIdentifier {
                return
            }

            self.appSwitchCollapseWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self,
                      !self.isCollapsed,
                      !self.isPopoverOpen,
                      !self.isCursorInMenuBar() else { return }
                self.collapse()
            }
            self.appSwitchCollapseWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private func refreshDisplayPresence() {
        // Detect if any non-built-in display (external monitor) is attached
        var hasExternal = false
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let id = CGDirectDisplayID(num.uint32Value)
                if CGDisplayIsBuiltin(id) == 0 {
                    hasExternal = true
                    break
                }
            }
        }
        isExternalDisplayConnected = hasExternal
    }

    private func evaluateDisplayAwareState(force: Bool) {
        let prevExternal = isExternalDisplayConnected
        refreshDisplayPresence()

        // Always reconcile separator length for the current screen geometry after wake / unplug,
        // even when expandOnExternalDisplay is disabled!
        if isCollapsed {
            separatorItem?.isVisible = true
            separatorItem?.length = collapsedSeparatorLength
        } else {
            separatorItem?.length = expandedSeparatorLength
            recoverSeparatorIfStuck(allowRecreate: false)
        }
        updateStatusBarVisuals()
        refreshZoneCounts()

        guard !isPresentationMode else { return }
        guard expandOnExternalDisplay else { return }
        if isExternalDisplayConnected && (force || !prevExternal) {
            expand(userInitiated: false)
        } else if !isExternalDisplayConnected && (force || prevExternal) {
            if defaults.bool(forKey: kHasSeenOnboarding) {
                collapse()
            }
        }
    }

    /// Reads menu bar slot positions (zero permissions via CGWindowListCopyWindowInfo)
    /// to show a helpful live count of icons in the hidden vs always-visible zones.
    func refreshZoneCounts() {
        guard let toggleFrame = toggleItem?.button?.window?.frame, toggleFrame.width > 0 else { return }
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let toggleMinX = toggleFrame.minX
        let toggleMaxX = toggleFrame.maxX
        let sepMinX = separatorItem?.button?.window?.frame.minX ?? (toggleMinX - 20)

        var leftCount = 0
        var rightCount = 0
        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard layer == 25 else { continue }
            guard let b = w[kCGWindowBounds as String] as? [String: Any],
                  let y = (b["Y"] as? NSNumber)?.doubleValue,
                  let x = (b["X"] as? NSNumber)?.doubleValue,
                  let width = (b["Width"] as? NSNumber)?.doubleValue,
                  y >= 0 && y <= 4,
                  width >= 14 && width <= 220 else { continue }

            // Skip our own toggle & separator slots
            if abs(x - Double(toggleMinX)) < 4.0 { continue }
            if abs(x - Double(sepMinX)) < 4.0 { continue }

            if x >= Double(toggleMaxX) - 2.0 {
                rightCount += 1
            } else if x < Double(toggleMinX) - 2.0 {
                leftCount += 1
            }
        }
        hiddenZoneCount = leftCount
        visibleZoneCount = rightCount
    }

    func toggleLaunchAtLogin(_ enable: Bool) {
        let dir = launchAgentURL.deletingLastPathComponent()
        if enable {
            guard let execPath = Bundle.main.executablePath else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": launchAgentLabel,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentURL)
                launchAtLogin = true
            }
        } else {
            try? FileManager.default.removeItem(at: launchAgentURL)
            launchAtLogin = false
        }
    }

    func cleanup() {
        autoCollapseTimer?.invalidate()
        appSwitchCollapseWorkItem?.cancel()
        hoverWorkItem?.cancel()
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
        if let obs = systemWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            systemWakeObserver = nil
        }
        expandVerifyWorkItem?.cancel()
        if let obs = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appActivateObserver = nil
        }
    }
}
