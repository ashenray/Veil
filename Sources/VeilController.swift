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
/// - `separatorItem` (left): expands dynamically to cover the widest display (1800–3840pt) when collapsed
///   (hiding all icons to its left without hitting macOS 26 Control Center's ~5016pt clamp),
///   and shrinks to a subtle hairline divider when expanded so users can easily ⌘-drag icons between zones.
final class VeilController: ObservableObject {
    private static let canonicalAppExecutablePath = "/Applications/Veil.app/Contents/MacOS/Veil"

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
    @Published private(set) var hasBuiltInDisplay: Bool = false
    @Published private(set) var isExternalDisplayConnected: Bool = false
    @Published private(set) var hiddenZoneCount: Int = 0
    @Published private(set) var visibleZoneCount: Int = 0
    @Published var launchAtLogin: Bool = false

    /// True only when a Mac with a built-in display (e.g. MacBook / iMac) is attached to an external display.
    /// Desktop Macs (Mac mini / Mac Studio / Mac Pro) have `hasBuiltInDisplay == false`, so their primary
    /// external monitor never pauses Auto-Hide or App-Switch Auto-Hide.
    var isDockedOnExternalDisplay: Bool {
        hasBuiltInDisplay && isExternalDisplayConnected
    }

    private var shouldPauseAutoHideForExternalDisplay: Bool {
        expandOnExternalDisplay && isDockedOnExternalDisplay
    }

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
    private var startupWorkItem: DispatchWorkItem?
    private var reconcileWorkItem: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var systemWakeObserver: NSObjectProtocol?
    private var appActivateObserver: NSObjectProtocol?
    private var isPopoverOpen: Bool = false
    private var stateBeforePresentationWasCollapsed: Bool = false
    private var lastUserExpandAt: Date = .distantPast
    private var expandVerifyWorkItem: DispatchWorkItem?
    private var recoveryStage1WorkItem: DispatchWorkItem?
    private var recoveryStage2WorkItem: DispatchWorkItem?
    private var recoveryPostRecreateWorkItem: DispatchWorkItem?
    private var collapseRefreshWorkItem: DispatchWorkItem?
    private var wakeCollapsedVerifyWorkItem: DispatchWorkItem?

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
            hasBuiltInDisplay = true
            isExternalDisplayConnected = true
            isCollapsed = true
            return
        }
        if launchAtLogin {
            healLaunchAgentIfNeeded()
        }
        refreshDisplayPresence()
        setupStatusItems()
        isInitialized = true
        observeScreenAndWakeChanges()

        // Wait briefly for WindowServer to lay out both items before checking order / applying initial state
        let startup = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.refreshDisplayPresence()
            self.checkItemOrder()
            if self.isPopoverOpen {
                self.refreshZoneCounts()
            }

            if self.shouldPauseAutoHideForExternalDisplay {
                self.expand(userInitiated: false)
            } else if self.defaults.bool(forKey: self.kHasSeenOnboarding) {
                self.collapse()
            } else {
                // First launch: stay expanded so the user immediately sees the divider and can ⌘-drag favorites!
                self.expand(userInitiated: false)
            }
        }
        startupWorkItem = startup
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: startup)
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

    private func areOnSameScreen(_ a: NSWindow, _ b: NSWindow) -> Bool {
        guard let sa = a.screen, let sb = b.screen else { return false }
        return sa == sb || sa.frame == sb.frame
    }

    private func cancelRecoveryWorkItems() {
        expandVerifyWorkItem?.cancel()
        expandVerifyWorkItem = nil
        recoveryStage1WorkItem?.cancel()
        recoveryStage1WorkItem = nil
        recoveryStage2WorkItem?.cancel()
        recoveryStage2WorkItem = nil
        recoveryPostRecreateWorkItem?.cancel()
        recoveryPostRecreateWorkItem = nil
        collapseRefreshWorkItem?.cancel()
        collapseRefreshWorkItem = nil
        wakeCollapsedVerifyWorkItem?.cancel()
        wakeCollapsedVerifyWorkItem = nil
    }

    /// Checks whether `separatorItem` is safely positioned to the LEFT of `toggleItem`.
    /// Prevents the classic menu-bar-hider bug of swallowing right-side favorite icons!
    @discardableResult
    func checkItemOrder() -> Bool {
        guard let toggleWindow = toggleItem?.button?.window,
              let sepWindow = separatorItem?.button?.window else {
            isOrderInverted = false
            return true
        }
        let tFrame = toggleWindow.frame
        let sFrame = sepWindow.frame
        guard tFrame.width > 0, sFrame.width > 0 else {
            isOrderInverted = false
            return true
        }
        guard areOnSameScreen(sepWindow, toggleWindow) else {
            return !isOrderInverted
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
            // Leaving Presentation Mode via toggle gently restores expanded icons in one pass
            setPresentationMode(false, forceExpandOnExit: true)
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

    func setPresentationMode(_ enable: Bool, forceExpandOnExit: Bool = false) {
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
            cancelRecoveryWorkItems()
            isCollapsed = true
            separatorItem?.isVisible = true
            separatorItem?.length = collapsedSeparatorLength
            updateStatusBarVisuals()
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        } else {
            isPresentationMode = false
            cancelRecoveryWorkItems()
            let shouldRestoreCollapsed = !forceExpandOnExit
                && stateBeforePresentationWasCollapsed
                && !shouldPauseAutoHideForExternalDisplay
            if shouldRestoreCollapsed {
                isCollapsed = true
                separatorItem?.isVisible = true
                separatorItem?.length = collapsedSeparatorLength
                updateStatusBarVisuals()
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                if isPopoverOpen {
                    let refreshWork = DispatchWorkItem { [weak self] in
                        self?.refreshZoneCounts()
                    }
                    collapseRefreshWorkItem = refreshWork
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: refreshWork)
                }
            } else {
                // Single unified expand path: sets lastUserExpandAt, runs cancellable recovery check,
                // checkItemOrder(), refreshZoneCounts() (if popover open), auto-collapse timer, and single haptic.
                expand(userInitiated: true)
            }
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
        appSwitchCollapseWorkItem?.cancel()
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

        cancelRecoveryWorkItems()
        isCollapsed = true
        separatorItem?.isVisible = true
        separatorItem?.length = collapsedSeparatorLength
        updateStatusBarVisuals()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)

        if isPopoverOpen {
            let refreshWork = DispatchWorkItem { [weak self] in
                self?.refreshZoneCounts()
            }
            collapseRefreshWorkItem = refreshWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: refreshWork)
        }
    }

    func expand(userInitiated: Bool) {
        autoCollapseTimer?.invalidate()
        appSwitchCollapseWorkItem?.cancel()
        hoverWorkItem?.cancel()
        cancelRecoveryWorkItems()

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
            if self.isPopoverOpen {
                self.refreshZoneCounts()
            }
            if userInitiated {
                self.scheduleAutoCollapseIfNeeded()
            }
        }
        expandVerifyWorkItem = verify
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: verify)
    }

    /// Detects if macOS Control Center left `separatorItem` stuck wide or off-screen after expand,
    /// and recovers via `isVisible` cycling (and full status-item recreation only when genuinely stuck wide).
    private func recoverSeparatorIfStuck(allowRecreate: Bool) {
        guard !isCollapsed else { return }
        guard let toggleWindow = toggleItem?.button?.window,
              let sepWindow = separatorItem?.button?.window else { return }
        guard areOnSameScreen(sepWindow, toggleWindow) else { return }

        let tFrame = toggleWindow.frame
        let sFrame = sepWindow.frame
        guard tFrame.width > 0 else { return }

        let widthStuckWide = sFrame.width > 60.0
        let widthZero = sFrame.width <= 0.5
        let farOffscreen = abs(sFrame.maxX - tFrame.minX) > 400.0

        if !allowRecreate {
            guard widthStuckWide || widthZero || farOffscreen else { return }
            cancelRecoveryWorkItems()

            // Stage 1: Cycle isVisible so Control Center tears down and re-lays out the slot at 12pt
            separatorItem?.isVisible = false
            separatorItem?.length = expandedSeparatorLength

            let stage1 = DispatchWorkItem { [weak self] in
                guard let self = self, !self.isCollapsed else { return }
                self.separatorItem?.length = self.expandedSeparatorLength
                self.separatorItem?.isVisible = true
                self.updateStatusBarVisuals()
                self.separatorItem?.button?.needsLayout = true

                let stage2 = DispatchWorkItem { [weak self] in
                    self?.recoverSeparatorIfStuck(allowRecreate: true)
                }
                self.recoveryStage2WorkItem = stage2
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20, execute: stage2)
            }
            recoveryStage1WorkItem = stage1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: stage1)
        } else {
            // Stage 2: Destructive recreate ONLY when genuinely stuck wide (> 60pt); never trigger
            // during fullscreen auto-hide or normal notch clipping when sFrame.width <= 60.0.
            guard widthStuckWide else { return }
            cancelRecoveryWorkItems()

            if let old = separatorItem {
                NSStatusBar.system.removeStatusItem(old)
            }
            let fresh = NSStatusBar.system.statusItem(withLength: expandedSeparatorLength)
            fresh.autosaveName = "com.ashenray.veil.separator"
            separatorItem = fresh
            updateStatusBarVisuals()
            onSeparatorRecreated?(fresh)

            let postRecreate = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.checkItemOrder()
                if self.isPopoverOpen {
                    self.refreshZoneCounts()
                }
            }
            recoveryPostRecreateWorkItem = postRecreate
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: postRecreate)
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
        // Don't auto-collapse when external display auto-expand is active on a docked MacBook/iMac
        if shouldPauseAutoHideForExternalDisplay {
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

    private func scheduleDisplayReconcile() {
        reconcileWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.evaluateDisplayAwareState(force: false)
        }
        reconcileWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func observeScreenAndWakeChanges() {
        // Coalesce screen-change, display-wake, and system-wake bursts into a single debounced reconcile
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleDisplayReconcile()
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleDisplayReconcile()
        }

        systemWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleDisplayReconcile()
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
            if self.shouldPauseAutoHideForExternalDisplay { return }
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
        var hasBuiltIn = false
        var hasExternal = false
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let id = CGDirectDisplayID(num.uint32Value)
                if CGDisplayIsBuiltin(id) != 0 {
                    hasBuiltIn = true
                } else {
                    hasExternal = true
                }
            }
        }
        hasBuiltInDisplay = hasBuiltIn
        isExternalDisplayConnected = hasExternal
    }

    private func nudgeCollapsedSeparatorWidth() {
        guard isCollapsed else { return }
        let target = collapsedSeparatorLength
        separatorItem?.isVisible = true
        // Use a distinct wide length first so AppKit/Control Center won't short-circuit an identical assignment
        separatorItem?.length = max(1800, target - 1)
        let restore = DispatchWorkItem { [weak self] in
            guard let self = self, self.isCollapsed else { return }
            self.separatorItem?.isVisible = true
            self.separatorItem?.length = self.collapsedSeparatorLength
            self.updateStatusBarVisuals()
        }
        wakeCollapsedVerifyWorkItem = restore
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: restore)
    }

    private func evaluateDisplayAwareState(force: Bool) {
        let prevDocked = isDockedOnExternalDisplay
        refreshDisplayPresence()
        let nowDocked = isDockedOnExternalDisplay

        if !isPresentationMode {
            if expandOnExternalDisplay {
                if nowDocked && (force || !prevDocked) {
                    expand(userInitiated: false)
                    return
                } else if !nowDocked && prevDocked {
                    if defaults.bool(forKey: kHasSeenOnboarding) {
                        collapse()
                        return
                    }
                }
            } else if !isCollapsed && !isPopoverOpen {
                scheduleAutoCollapseIfNeeded()
            }
        }

        // Always reconcile separator length for the current screen geometry after wake / unplug,
        // even when expandOnExternalDisplay is disabled or state did not transition.
        if isCollapsed {
            cancelRecoveryWorkItems()
            separatorItem?.isVisible = true
            let currentWidth = separatorItem?.button?.window?.frame.width ?? 0
            if currentWidth > 0 && currentWidth < 200.0 {
                nudgeCollapsedSeparatorWidth()
            } else {
                separatorItem?.length = collapsedSeparatorLength
                let verify = DispatchWorkItem { [weak self] in
                    guard let self = self, self.isCollapsed else { return }
                    let width = self.separatorItem?.button?.window?.frame.width ?? 0
                    if width > 0 && width < 200.0 {
                        self.nudgeCollapsedSeparatorWidth()
                    }
                }
                wakeCollapsedVerifyWorkItem = verify
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20, execute: verify)
            }
        } else {
            separatorItem?.isVisible = true
            separatorItem?.length = expandedSeparatorLength
            recoverSeparatorIfStuck(allowRecreate: false)
        }
        updateStatusBarVisuals()
        if isPopoverOpen {
            refreshZoneCounts()
        }
    }

    /// Reads menu bar slot positions (zero permissions via CGWindowListCopyWindowInfo)
    /// to show a helpful live count of icons in the hidden vs always-visible zones.
    /// Only runs while the popover is open to avoid unnecessary window-list queries.
    func refreshZoneCounts() {
        guard isPopoverOpen else { return }
        guard let toggleWindow = toggleItem?.button?.window,
              toggleWindow.frame.width > 0,
              let screen = toggleWindow.screen ?? NSScreen.main,
              let screenNum = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return
        }

        let displayID = CGDirectDisplayID(screenNum.uint32Value)
        let displayBounds = CGDisplayBounds(displayID)
        let screenMinY = Double(displayBounds.minY)
        let screenMaxX = Double(displayBounds.maxX)

        let toggleFrame = toggleWindow.frame
        let toggleMidX = Double(toggleFrame.midX)

        let sepFrameOnSameScreen: NSRect? = {
            guard let sepWindow = separatorItem?.button?.window,
                  sepWindow.frame.width > 0,
                  areOnSameScreen(sepWindow, toggleWindow) else {
                return nil
            }
            return sepWindow.frame
        }()

        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        var leftCount = 0
        var rightCount = 0

        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard layer == 25 else { continue }
            guard let b = w[kCGWindowBounds as String] as? [String: Any],
                  let y = (b["Y"] as? NSNumber)?.doubleValue,
                  let x = (b["X"] as? NSNumber)?.doubleValue,
                  let width = (b["Width"] as? NSNumber)?.doubleValue,
                  abs(y - screenMinY) <= 4.0,
                  width >= 14 && width <= 220 else { continue }

            let wMinX = x
            let wMaxX = x + width
            let wMidX = x + width * 0.5

            // Frame-overlap checks cleanly skip Veil's own toggleItem & separatorItem even when
            // macOS 26 Tahoe Control Center adds 16pt horizontal slot padding (8pt each side).
            if wMaxX > Double(toggleFrame.minX) + 2.0 && wMinX < Double(toggleFrame.maxX) - 2.0 {
                continue
            }
            if let sFrame = sepFrameOnSameScreen,
               wMaxX > Double(sFrame.minX) + 2.0 && wMinX < Double(sFrame.maxX) - 2.0 {
                continue
            }

            if wMidX > toggleMidX {
                if wMinX <= screenMaxX + 4.0 {
                    rightCount += 1
                }
            } else {
                leftCount += 1
            }
        }
        hiddenZoneCount = leftCount
        visibleZoneCount = rightCount
    }

    private var preferredLaunchExecutablePath: String? {
        if FileManager.default.isExecutableFile(atPath: Self.canonicalAppExecutablePath) {
            return Self.canonicalAppExecutablePath
        }
        return Bundle.main.executablePath
    }

    @discardableResult
    private func writeLaunchAgentPlist(executablePath: String) -> Bool {
        let dir = launchAgentURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else {
            return false
        }
        do {
            try data.write(to: launchAgentURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func healLaunchAgentIfNeeded() {
        guard FileManager.default.fileExists(atPath: launchAgentURL.path),
              let preferredPath = preferredLaunchExecutablePath else {
            return
        }
        guard let data = try? Data(contentsOf: launchAgentURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            writeLaunchAgentPlist(executablePath: preferredPath)
            return
        }
        let currentPath = (plist["ProgramArguments"] as? [String])?.first ?? ""
        let currentExists = !currentPath.isEmpty && FileManager.default.isExecutableFile(atPath: currentPath)
        if currentPath != preferredPath && (!currentExists || preferredPath == Self.canonicalAppExecutablePath) {
            writeLaunchAgentPlist(executablePath: preferredPath)
        }
    }

    func toggleLaunchAtLogin(_ enable: Bool) {
        if enable {
            guard let execPath = preferredLaunchExecutablePath else { return }
            if writeLaunchAgentPlist(executablePath: execPath) {
                launchAtLogin = true
            }
        } else {
            try? FileManager.default.removeItem(at: launchAgentURL)
            launchAtLogin = false
        }
    }

    func cleanup() {
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
        appSwitchCollapseWorkItem?.cancel()
        appSwitchCollapseWorkItem = nil
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
        startupWorkItem?.cancel()
        startupWorkItem = nil
        reconcileWorkItem?.cancel()
        reconcileWorkItem = nil
        cancelRecoveryWorkItems()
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
        if let obs = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appActivateObserver = nil
        }
    }
}
