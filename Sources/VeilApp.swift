import SwiftUI
import AppKit
import Carbon

// MARK: - Calm Optical Surface System (Sister Aesthetic to Vesper)
private struct OpticalSurface {
    let colorScheme: ColorScheme

    var cardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.72)
    }
    var cardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.075)
    }
    var recessedTrack: Color {
        colorScheme == .dark ? Color.black.opacity(0.26) : Color.black.opacity(0.06)
    }
    var segmentThumb: Color {
        colorScheme == .dark ? Color.white.opacity(0.16) : Color.white
    }
    var segmentThumbBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.06)
    }
    var subtleShadow: Color {
        colorScheme == .dark ? Color.black.opacity(0.24) : Color.black.opacity(0.08)
    }
    var statusGreen: Color {
        colorScheme == .dark ? Color(red: 0.28, green: 0.82, blue: 0.48) : Color(red: 0.16, green: 0.68, blue: 0.36)
    }
    var statusAmber: Color {
        colorScheme == .dark ? Color(red: 0.96, green: 0.68, blue: 0.24) : Color(red: 0.84, green: 0.48, blue: 0.06)
    }
}

// MARK: - Quiet Header Icon Button
private struct HeaderIconButton: View {
    let icon: String
    let helpText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isHovered ? Color.primary : Color.secondary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

// MARK: - Conditional Tooltip Helper
private extension View {
    @ViewBuilder
    func optionalHelp(_ text: String?) -> some View {
        if let text = text, !text.isEmpty {
            self.help(text)
        } else {
            self
        }
    }
}

// MARK: - Recessed Segmented Track
private struct SegmentedTrack<Item: Identifiable>: View {
    let items: [Item]
    let selectedID: Item.ID
    let label: (Item) -> String
    let itemDescription: ((Item) -> String)?
    let onSelect: (Item) -> Void

    init(
        items: [Item],
        selectedID: Item.ID,
        label: @escaping (Item) -> String,
        itemDescription: ((Item) -> String)? = nil,
        onSelect: @escaping (Item) -> Void
    ) {
        self.items = items
        self.selectedID = selectedID
        self.label = label
        self.itemDescription = itemDescription
        self.onSelect = onSelect
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredID: Item.ID? = nil

    var body: some View {
        let surf = OpticalSurface(colorScheme: colorScheme)
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isSelected = selectedID == item.id
                let isHovered = hoveredID == item.id && !isSelected
                let description = itemDescription?(item)
                Button(action: { onSelect(item) }) {
                    Text(label(item))
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    isSelected
                                        ? surf.segmentThumb
                                        : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                                )
                                .shadow(
                                    color: isSelected ? surf.subtleShadow : Color.clear,
                                    radius: colorScheme == .light ? 2.0 : 1.0,
                                    x: 0,
                                    y: 0.5
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(isSelected ? surf.segmentThumbBorder : Color.clear, lineWidth: 0.6)
                        )
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(description ?? label(item)))
                .optionalHelp(description)
                .onHover { h in
                    hoveredID = h ? item.id : (hoveredID == item.id ? nil : hoveredID)
                }
            }
        }
        .padding(2)
        .background(surf.recessedTrack, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(surf.cardBorder.opacity(0.75), lineWidth: 0.5)
        )
    }
}

// MARK: - Keyboard Shortcut Keycap
private struct KeyCap: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08), lineWidth: 0.5)
            )
    }
}

// MARK: - Veil Optical Control Center Popover View
struct VeilPopoverView: View {
    @ObservedObject var controller: VeilController
    @ObservedObject var updater: UpdateChecker
    @Environment(\.colorScheme) private var colorScheme
    @State private var isToggleHovered = false
    @State private var isPresentationHovered = false
    @State private var isUpdateBadgeHovered = false
    @State private var isCheckButtonHovered = false
    @State private var isSysSettingsHovered = false

    init(controller: VeilController, updater: UpdateChecker = UpdateChecker()) {
        self.controller = controller
        self.updater = updater
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.2"
    }

    var body: some View {
        let surf = OpticalSurface(colorScheme: colorScheme)

        VStack(spacing: 12) {
            // 1. Quiet Header Bar
            HStack(spacing: 6) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Veil")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text("v\(appVersion)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                if let update = updater.availableUpdate {
                    Button(action: { updater.openReleasePage() }) {
                        HStack(spacing: 2.5) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(update.tag)
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(Color.accentColor.opacity(
                                    colorScheme == .dark
                                        ? (isUpdateBadgeHovered ? 0.30 : 0.20)
                                        : (isUpdateBadgeHovered ? 0.20 : 0.13)
                                ))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.6)
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .onHover { isUpdateBadgeHovered = $0 }
                    .help(L("update.available.help", update.tag))
                }
                Spacer()
                HStack(spacing: 2) {
                    HeaderIconButton(icon: "power", helpText: L("quit.help")) {
                        NSApp.terminate(nil)
                    }
                }
            }
            .padding(.horizontal, 2)

            // 2. Live Menu Bar Partition Map & Instant Toggle Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(
                            controller.isOrderInverted
                                ? surf.statusAmber
                                : (controller.isPresentationMode
                                    ? Color.accentColor
                                    : (controller.isCollapsed ? Color.accentColor : surf.statusGreen))
                        )
                        .frame(width: 6, height: 6)
                    Text(
                        controller.isOrderInverted
                            ? L("status.inverted")
                            : (controller.isPresentationMode
                                ? L("status.presentation")
                                : (controller.isCollapsed ? L("status.collapsed") : L("status.expanded")))
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    Spacer()
                    Button(action: { controller.toggle() }) {
                        HStack(spacing: 4) {
                            Image(systemName: controller.isCollapsed ? "chevron.left" : "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(controller.isCollapsed ? L("action.expand") : L("action.collapse"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    Color.accentColor.opacity(
                                        colorScheme == .dark
                                            ? (isToggleHovered ? 0.30 : 0.22)
                                            : (isToggleHovered ? 0.20 : 0.13)
                                    )
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.42), lineWidth: 0.6)
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .onHover { isToggleHovered = $0 }
                }

                // Visual Two-Zone Partition Diagram
                HStack(spacing: 6) {
                    // Left: Hidden Zone
                    HStack(spacing: 4) {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.tertiary)
                        Text(L("zone.hidden"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(surf.recessedTrack)
                    )

                    // Center Divider representation (│ ‹)
                    HStack(spacing: 3) {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.45))
                            .frame(width: 1, height: 12)
                        Image(systemName: controller.glyphStyle.symbolName(isCollapsed: controller.isCollapsed))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 2)

                    // Right: Always-Visible Favorites Zone
                    HStack(spacing: 4) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                        Text(L("zone.visible"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(surf.segmentThumb)
                            .shadow(color: surf.subtleShadow, radius: colorScheme == .light ? 1.5 : 0.8, x: 0, y: 0.5)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(surf.segmentThumbBorder, lineWidth: 0.6)
                    )
                }

                if controller.isOrderInverted {
                    Text(L("hint.inverted"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(surf.statusAmber)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(L("hint.drag"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(surf.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(surf.cardBorder, lineWidth: 0.75)
            )

            // 2.5 Clean Presentation / Recording Mode Tile (One-Click or ⌃⌥H)
            Button(action: { controller.togglePresentationMode() }) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(
                                controller.isPresentationMode
                                    ? Color.accentColor
                                    : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08)
                            )
                            .frame(width: 24, height: 24)
                        Image(systemName: "play.rectangle.on.rectangle.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(controller.isPresentationMode ? Color.white : Color.secondary)
                    }
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(L("presentation.title"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(controller.isPresentationMode ? L("presentation.active.sub") : L("presentation.idle.sub"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    KeyCap(text: "⌃⌥H")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            controller.isPresentationMode
                                ? (colorScheme == .dark ? Color.white.opacity(0.095) : Color.white.opacity(0.95))
                                : (isPresentationHovered
                                    ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.88))
                                    : surf.cardFill)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            controller.isPresentationMode ? Color.accentColor.opacity(0.42) : surf.cardBorder,
                            lineWidth: 0.75
                        )
                )
            }
            .buttonStyle(.plain)
            .onHover { isPresentationHovered = $0 }

            // 3. Controls & Behavior Card
            VStack(alignment: .leading, spacing: 10) {
                // Auto-collapse delay
                HStack(spacing: 10) {
                    Text(L("setting.autocollapse"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    SegmentedTrack(
                        items: AutoCollapseOption.allCases,
                        selectedID: controller.autoCollapse.id,
                        label: { $0.label }
                    ) { opt in
                        controller.autoCollapse = opt
                    }
                }

                // Separator Icon Style
                HStack(spacing: 10) {
                    Text(L("setting.icon"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    SegmentedTrack(
                        items: VeilGlyphStyle.allCases,
                        selectedID: controller.glyphStyle.id,
                        label: { $0.previewGlyph },
                        itemDescription: { L($0.labelKey) }
                    ) { style in
                        controller.glyphStyle = style
                    }
                }

                Divider().opacity(0.45)

                // Collapse Immediately When Switching Back to Work Window
                HStack {
                    Text(L("setting.appswitch"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.9))
                    Spacer()
                    Toggle("", isOn: $controller.collapseOnAppSwitch)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                // Hover to Expand
                HStack {
                    Text(L("setting.hover"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.9))
                    Spacer()
                    Toggle("", isOn: $controller.hoverToExpand)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                // Display-Aware Auto-Expand on External Monitor (only applicable on Macs with a built-in display)
                if controller.hasBuiltInDisplay {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("setting.external"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.9))
                            Text(controller.isExternalDisplayConnected ? L("display.external.on") : L("display.builtin.only"))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Toggle("", isOn: $controller.expandOnExternalDisplay)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                }

                // Launch at Login
                HStack {
                    Text(L("setting.launch"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.9))
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { controller.launchAtLogin },
                        set: { controller.toggleLaunchAtLogin($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                // Quiet GitHub Releases Update Row
                HStack(spacing: 6) {
                    Text(L("update.label"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.9))
                    if case .checking = updater.status {
                        Text(L("update.checking"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    } else if case .upToDate = updater.status {
                        Text(L("update.uptodate"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(surf.statusGreen)
                    } else if case .failed = updater.status {
                        Text(L("update.failed"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let update = updater.availableUpdate {
                        Button(action: { updater.openReleasePage() }) {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text(L("update.download", update.tag))
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.14))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.6)
                            )
                            .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    } else {
                        Button(action: { updater.checkForUpdates(manual: true) }) {
                            Text(L("update.check"))
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(
                                            Color.primary.opacity(
                                                colorScheme == .dark
                                                    ? (isCheckButtonHovered ? 0.13 : 0.08)
                                                    : (isCheckButtonHovered ? 0.10 : 0.06)
                                            )
                                        )
                                )
                                .foregroundStyle(isCheckButtonHovered ? Color.primary : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .disabled(updater.status == .checking)
                        .opacity(updater.status == .checking ? 0.55 : 1.0)
                        .onHover { isCheckButtonHovered = $0 }
                    }
                }

                // Direct Shortcut to macOS System Menu Bar Settings
                Button(action: { controller.openSystemMenuBarSettings() }) {
                    HStack(spacing: 5) {
                        Text(L("setting.sysmenubar"))
                            .font(.system(size: 10.5, weight: .medium))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(isSysSettingsHovered ? Color.primary : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(isSysSettingsHovered ? 0.07 : 0.035))
                    )
                }
                .buttonStyle(.plain)
                .onHover { isSysSettingsHovered = $0 }

                // Footer Keycap Hint
                HStack(spacing: 6) {
                    KeyCap(text: "⌃⌥M")
                    Spacer()
                    Text(L("hint.footer"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(surf.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(surf.cardBorder, lineWidth: 0.75)
            )
        }
        .padding(16)
        .frame(width: 332)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Interactive Status Bar Overlay (Left Click = Toggle, Right Click = Settings, Hover = Auto-Expand, Scroll = Expand/Collapse)
final class VeilStatusOverlayView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onHoverEnter: (() -> Void)?
    var onHoverExit: (() -> Void)?
    var onScrollToggle: ((Bool) -> Void)?

    private var trackingAreaRef: NSTrackingArea?
    private var scrollAccumulator: CGFloat = 0

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            super.mouseDown(with: event)
            return
        }
        if event.modifierFlags.contains(.control) {
            onRightClick?()
        } else {
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverEnter?()
    }

    override func mouseExited(with event: NSEvent) {
        onHoverExit?()
    }

    override func scrollWheel(with event: NSEvent) {
        // Ignore trackpad inertia / momentum coasting so a single flick never double-toggles
        if event.momentumPhase != [] {
            scrollAccumulator = 0
            return
        }
        if event.phase.contains(.began) || event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            scrollAccumulator = 0
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                return
            }
        }

        let primary = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
            ? event.scrollingDeltaY
            : event.scrollingDeltaX
        guard abs(primary) > 0.1 else { return }
        scrollAccumulator += primary
        let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 14.0 : 1.0
        if abs(scrollAccumulator) >= threshold {
            let expand = scrollAccumulator > 0
            scrollAccumulator = 0
            onScrollToggle?(expand)
        }
    }
}

// MARK: - AppDelegate
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var controller: VeilController!
    private let updater = UpdateChecker()
    private var popover: NSPopover!
    private var hostingController: NSHostingController<VeilPopoverView>!
    private let hotKeys = HotKeyManager()
    private var popoverLastClosedAt: Date = .distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard: exit cleanly if another Veil instance is already running
        if let bundleID = Bundle.main.bundleIdentifier {
            let currentPID = ProcessInfo.processInfo.processIdentifier
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != currentPID && !$0.isTerminated }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)

        controller = VeilController()
        controller.onTogglePopoverRequested = { [weak self] in
            self?.showPopover()
        }
        updater.scheduleAutoCheck()

        if let toggleBtn = controller.toggleItem.button {
            let overlay = VeilStatusOverlayView(frame: toggleBtn.bounds)
            overlay.autoresizingMask = [.width, .height]
            overlay.onLeftClick = { [weak self] in self?.controller.toggle() }
            overlay.onRightClick = { [weak self] in self?.togglePopover() }
            overlay.onHoverEnter = { [weak self] in self?.controller.handleHoverEntered() }
            overlay.onHoverExit = { [weak self] in self?.controller.handleHoverExited() }
            overlay.onScrollToggle = { [weak self] expand in self?.controller.handleScroll(expand: expand) }
            toggleBtn.addSubview(overlay)
        }

        // Right-clicking or scrolling the hairline separator also works seamlessly
        attachSeparatorOverlay(to: controller.separatorItem)
        controller.onSeparatorRecreated = { [weak self] item in
            self?.attachSeparatorOverlay(to: item)
        }

        hostingController = NSHostingController(rootView: VeilPopoverView(controller: controller, updater: updater))
        if #available(macOS 13.0, *) {
            hostingController.sizingOptions = [.preferredContentSize]
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = hostingController

        // Register global hotkeys:
        // ⌃⌥M = Toggle Expand / Collapse
        // ⌃⌥H = Toggle Clean Presentation / Recording Mode
        let mods = UInt32(controlKey | optionKey)
        hotKeys.register(id: 1, keyCode: UInt32(kVK_ANSI_M), modifiers: mods) { [weak self] in
            self?.controller.toggle()
        }
        hotKeys.register(id: 2, keyCode: UInt32(kVK_ANSI_H), modifiers: mods) { [weak self] in
            self?.controller.togglePresentationMode()
        }

        // On first launch, pop open the clean visual guide so the user immediately sees how to ⌘-drag favorites!
        if controller.shouldShowOnboardingOnFirstLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                self?.showPopover()
                self?.controller.markOnboardingSeen()
            }
        }
    }

    private func attachSeparatorOverlay(to item: NSStatusItem?) {
        guard let sepBtn = item?.button else { return }
        let sepOverlay = VeilStatusOverlayView(frame: sepBtn.bounds)
        sepOverlay.autoresizingMask = [.width, .height]
        sepOverlay.onLeftClick = { [weak self] in self?.controller.toggle() }
        sepOverlay.onRightClick = { [weak self] in self?.togglePopover() }
        sepOverlay.onScrollToggle = { [weak self] expand in self?.controller.handleScroll(expand: expand) }
        sepBtn.addSubview(sepOverlay)
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeys.unregisterAll()
        controller?.cleanup()
    }

    func popoverDidClose(_ notification: Notification) {
        popoverLastClosedAt = Date()
        controller.setPopoverOpen(false)
    }

    private func showPopover() {
        guard let button = controller.toggleItem.button else { return }
        if !popover.isShown {
            controller.setPopoverOpen(true)
            hostingController.view.layoutSubtreeIfNeeded()
            popover.contentSize = hostingController.view.fittingSize
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if Date().timeIntervalSince(popoverLastClosedAt) < 0.25 {
            return
        } else {
            showPopover()
        }
    }
}

@main
struct VeilMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
