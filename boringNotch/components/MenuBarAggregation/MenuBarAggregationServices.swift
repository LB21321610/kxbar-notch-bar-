//
//  MenuBarAggregationServices.swift
//  boringNotch
//

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

final class MenuBarExtrasProbe {
    private let workspace: NSWorkspace
    private let messagingTimeout: Float

    init(workspace: NSWorkspace = .shared, messagingTimeout: Float = 0.18) {
        self.workspace = workspace
        self.messagingTimeout = messagingTimeout
    }

    func scan() -> (report: ProbeReport, cache: ProbeCache) {
        let start = Date()
        guard AXIsProcessTrusted() else {
            return (
                ProbeReport(
                    icons: [],
                    duration: Date().timeIntervalSince(start),
                    failures: ["accessibilityPermissionMissing"]
                ),
                ProbeCache()
            )
        }

        var snapshots: [MenuBarIconSnapshot] = []
        var handles: [String: AXElementHandle] = [:]
        var failures: [String] = []

        let menuBarScreens = NSScreen.screens
        for app in workspace.runningApplications where app.processIdentifier > 0 {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, messagingTimeout)

            for (ordinal, candidate) in extrasMenuBarItems(for: appElement).enumerated() {
                guard
                    let snapshot = snapshot(
                        for: candidate,
                        ordinal: ordinal,
                        owner: app,
                        screens: menuBarScreens,
                        failures: &failures
                    )
                else { continue }

                snapshots.append(snapshot)
                handles[snapshot.id] = AXElementHandle(element: candidate, identity: snapshot.identity)
            }
        }

        let uniqueSnapshots = deduplicate(snapshots)
        let uniqueIDs = Set(uniqueSnapshots.map(\.id))
        handles = handles.filter { uniqueIDs.contains($0.key) }

        return (
            ProbeReport(
                icons: uniqueSnapshots.sorted { left, right in
                    let leftX = left.identity.lastKnownFrame?.minX ?? .greatestFiniteMagnitude
                    let rightX = right.identity.lastKnownFrame?.minX ?? .greatestFiniteMagnitude
                    return leftX < rightX
                },
                duration: Date().timeIntervalSince(start),
                failures: Array(Set(failures)).sorted()
            ),
            ProbeCache(handlesByStableID: handles)
        )
    }

    private func extrasMenuBarItems(for appElement: AXUIElement) -> [AXUIElement] {
        guard let extrasBar = copyValue(appElement, kAXExtrasMenuBarAttribute as CFString) as AXUIElement? else {
            return []
        }

        return descendants(of: extrasBar, maxDepth: 4)
        .filter { role(of: $0) == (kAXMenuBarItemRole as String) }
    }

    private func snapshot(
        for element: AXUIElement,
        ordinal: Int,
        owner app: NSRunningApplication,
        screens: [NSScreen],
        failures: inout [String]
    ) -> MenuBarIconSnapshot? {
        let role = role(of: element)
        guard role == (kAXMenuBarItemRole as String) else { return nil }
        guard
            let rawFrame = frame(of: element),
            let frame = normalizedStatusItemFrame(rawFrame, screens: screens)
        else {
            return nil
        }

        let actions = actionNames(of: element)
        let supportsAXPress = actions.contains(kAXPressAction as String)
        let axIdentifier = normalizedTitle(stringAttribute(element, kAXIdentifierAttribute as CFString))
        let title = normalizedTitle(
            stringAttribute(element, kAXTitleAttribute as CFString)
                ?? stringAttribute(element, kAXDescriptionAttribute as CFString)
                ?? stringAttribute(element, kAXHelpAttribute as CFString)
        )
        guard title != nil || app.bundleIdentifier != nil else { return nil }

        let positionWritable = isSettable(element, kAXPositionAttribute as CFString)
        let visibilityWritable = isSettable(element, kAXHiddenAttribute as CFString)
        let stableID = Self.stableID(
            bundleID: app.bundleIdentifier,
            processID: app.processIdentifier,
            axIdentifier: axIdentifier,
            title: title,
            role: role,
            ordinal: ordinal,
            frame: frame
        )
        let frameFingerprint = Self.frameFingerprint(frame)
        let now = Date()

        if !supportsAXPress {
            let ownerName = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
            failures.append("missingAXPress:\(ownerName)")
        }

        let identity = MenuBarIconIdentity(
            stableID: stableID,
            bundleID: app.bundleIdentifier,
            processID: app.processIdentifier,
            axIdentifier: axIdentifier,
            axTitle: title,
            role: role,
            lastKnownFrame: frame,
            frameFingerprint: frameFingerprint,
            firstSeenAt: now,
            lastSeenAt: now
        )

        return MenuBarIconSnapshot(
            identity: identity,
            capabilities: MenuBarIconCapabilities(
                discoverable: true,
                hasFrame: true,
                supportsAXPress: supportsAXPress,
                supportsCoordinateClick: true,
                supportsVisibilityWrite: visibilityWritable,
                supportsPositionWrite: positionWritable
            ),
            ownerName: app.localizedName ?? app.bundleIdentifier,
            isAvailable: true,
            diagnostics: actions.isEmpty ? ["noAXActionsExposed"] : []
        )
    }

    private func isLikelyStatusItemFrame(_ frame: CGRect, screens: [NSScreen]) -> Bool {
        normalizedStatusItemFrame(frame, screens: screens) != nil
    }

    private func normalizedStatusItemFrame(_ frame: CGRect, screens: [NSScreen]) -> CGRect? {
        guard frame.width >= 4, frame.width <= 140, frame.height >= 4, frame.height <= 64 else {
            return nil
        }

        for screen in screens {
            let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
            let topBandHeight = max(44, menuBarHeight + 14)
            let appKitTopBand = CGRect(
                x: screen.frame.minX,
                y: screen.frame.maxY - topBandHeight,
                width: screen.frame.width,
                height: topBandHeight
            )

            let displayBounds = Self.displayBounds(for: screen) ?? screen.frame
            let quartzTopBand = CGRect(
                x: displayBounds.minX,
                y: displayBounds.minY,
                width: screen.frame.width,
                height: topBandHeight
            )
            let horizontallyOnQuartzScreen = frame.maxX >= displayBounds.minX && frame.minX <= displayBounds.maxX
            let horizontallyOnAppKitScreen = frame.maxX >= screen.frame.minX && frame.minX <= screen.frame.maxX

            if horizontallyOnQuartzScreen && quartzTopBand.intersects(frame) {
                return frame
            }

            if horizontallyOnAppKitScreen && appKitTopBand.intersects(frame) {
                return Self.convertAppKitFrameToQuartz(frame, screen: screen, displayBounds: displayBounds)
            }
        }

        return nil
    }

    private func deduplicate(_ snapshots: [MenuBarIconSnapshot]) -> [MenuBarIconSnapshot] {
        var seen: Set<String> = []
        var result: [MenuBarIconSnapshot] = []
        for snapshot in snapshots {
            guard !seen.contains(snapshot.id) else { continue }
            seen.insert(snapshot.id)
            result.append(snapshot)
        }
        return result
    }

    static func stableID(
        bundleID: String?,
        processID: pid_t,
        axIdentifier: String?,
        title: String?,
        role: String,
        ordinal: Int,
        frame: CGRect?
    ) -> String {
        let owner = bundleID ?? "pid-\(processID)"
        let elementKey = axIdentifier?.isEmpty == false ? "axid-\(axIdentifier!)" : "slot-\(ordinal)"
        return [
            idComponent(owner),
            idComponent(role),
            idComponent(elementKey),
            frameFingerprint(frame)
        ]
        .joined(separator: "|")
    }

    static func legacyStableID(
        bundleID: String?,
        processID: pid_t,
        title: String?,
        role: String,
        frame: CGRect?
    ) -> String {
        [
            bundleID ?? "pid-\(processID)",
            role,
            title?.isEmpty == false ? title! : "untitled",
            frameFingerprint(frame)
        ]
        .joined(separator: "|")
        .replacingOccurrences(of: " ", with: "_")
    }

    static func frameFingerprint(_ frame: CGRect?) -> String {
        guard let frame else { return "no-frame" }
        return "\(Int(frame.width.rounded()))x\(Int(frame.height.rounded()))"
    }

    private static func idComponent(_ value: String) -> String {
        value
            .replacingOccurrences(of: "|", with: "_")
            .replacingOccurrences(of: " ", with: "_")
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        (copyValue(element, kAXChildrenAttribute as CFString) as [AXUIElement]?) ?? []
    }

    private func descendants(of element: AXUIElement, maxDepth: Int) -> [AXUIElement] {
        guard maxDepth > 0 else { return [] }
        let directChildren = children(of: element)
        return directChildren + directChildren.flatMap { descendants(of: $0, maxDepth: maxDepth - 1) }
    }

    private func role(of element: AXUIElement) -> String {
        stringAttribute(element, kAXRoleAttribute as CFString) ?? ""
    }

    private func actionNames(of element: AXUIElement) -> Set<String> {
        var value: CFArray?
        let error = AXUIElementCopyActionNames(element, &value)
        guard error == .success, let actions = value as? [String] else { return [] }
        return Set(actions)
    }

    private func isSettable(_ element: AXUIElement, _ attribute: CFString) -> Bool {
        var settable = DarwinBoolean(false)
        let error = AXUIElementIsAttributeSettable(element, attribute, &settable)
        return error == .success && settable.boolValue
    }

    private func normalizedTitle(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        copyValue(element, attribute) as String?
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        guard
            let positionValue = copyValue(element, kAXPositionAttribute as CFString) as AXValue?,
            let sizeValue = copyValue(element, kAXSizeAttribute as CFString) as AXValue?
        else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue, .cgPoint, &point)
        AXValueGetValue(sizeValue, .cgSize, &size)
        guard size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }

    private func copyValue<T>(_ element: AXUIElement, _ attribute: CFString) -> T? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard error == .success else { return nil }
        return value as? T
    }

    private static func displayBounds(for screen: NSScreen) -> CGRect? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDisplayBounds(CGDirectDisplayID(number.uint32Value))
    }

    private static func convertAppKitFrameToQuartz(
        _ frame: CGRect,
        screen: NSScreen,
        displayBounds: CGRect
    ) -> CGRect {
        CGRect(
            x: displayBounds.minX + (frame.minX - screen.frame.minX),
            y: displayBounds.minY + (screen.frame.maxY - frame.maxY),
            width: frame.width,
            height: frame.height
        )
    }
}

final class MenuBarIconCaptureService {
    func captureIcon(for snapshot: MenuBarIconSnapshot) -> NSImage? {
        guard
            CGPreflightScreenCaptureAccess(),
            let frame = snapshot.identity.lastKnownFrame,
            let image = CGWindowListCreateImage(
                frame,
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID,
                [.bestResolution]
            )
        else {
            return nil
        }
        return NSImage(cgImage: image, size: frame.size)
    }
}

final class MenuBarInteractionProxy {
    func setHidden(_ hidden: Bool, icon: ManagedMenuBarIcon, cache: ProbeCache) -> Bool {
        guard
            icon.snapshot.capabilities.supportsVisibilityWrite,
            let handle = cache.handlesByStableID[icon.id]
        else {
            return false
        }

        guard let value = hidden ? kCFBooleanTrue : kCFBooleanFalse else {
            return false
        }
        return AXUIElementSetAttributeValue(handle.element, kAXHiddenAttribute as CFString, value) == .success
    }

    func click(icon: ManagedMenuBarIcon, cache: ProbeCache) -> MenuBarProxyClickResult {
        let start = Date()
        guard AXIsProcessTrusted() else {
            return .failed(reason: "accessibilityPermissionMissing", duration: Date().timeIntervalSince(start))
        }

        if icon.snapshot.capabilities.supportsAXPress, let handle = cache.handlesByStableID[icon.id] {
            let error = AXUIElementPerformAction(handle.element, kAXPressAction as CFString)
            if error == .success {
                return .success(method: "AXPress", duration: Date().timeIntervalSince(start))
            }
        }

        if icon.snapshot.capabilities.supportsCoordinateClick, let frame = icon.snapshot.identity.lastKnownFrame {
            performCoordinateClick(at: CGPoint(x: frame.midX, y: frame.midY))
            return .success(method: "CoordinateClick", duration: Date().timeIntervalSince(start))
        }

        return .failed(reason: "unsupportedElement", duration: Date().timeIntervalSince(start))
    }

    private func performCoordinateClick(at point: CGPoint) {
        guard
            let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
            let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        else {
            return
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
