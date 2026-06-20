//
//  MenuBarAggregationController.swift
//  boringNotch
//

import AppKit
import ApplicationServices
import Combine
import Defaults
import Foundation

@MainActor
final class MenuBarAggregationController: ObservableObject {
    static let shared = MenuBarAggregationController()

    @Published private(set) var icons: [ManagedMenuBarIcon] = []
    @Published private(set) var thumbnails: [String: NSImage] = [:]
    @Published private(set) var lastReport = ProbeReport(icons: [], duration: 0, failures: [])
    @Published private(set) var lastClickMessage: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var accessibilityTrusted = AXIsProcessTrusted()
    @Published private(set) var screenCaptureTrusted = CGPreflightScreenCaptureAccess()

    private let probe = MenuBarExtrasProbe()
    private let captureService = MenuBarIconCaptureService()
    private let interactionProxy = MenuBarInteractionProxy()
    private var cache = ProbeCache()
    private var refreshTask: Task<(report: ProbeReport, cache: ProbeCache), Never>?
    private var refreshGeneration = 0
    private var timer: Timer?

    private init() {
        startMonitoring()
    }

    deinit {
        timer?.invalidate()
        refreshTask?.cancel()
    }

    var proxiedIcons: [ManagedMenuBarIcon] {
        activePanelIcons
    }

    var activePanelIcons: [ManagedMenuBarIcon] {
        let mode = resolvedMode
        guard mode != .off else { return [] }

        return icons
            .filter { icon in
                switch mode {
                case .off:
                    return false
                case .normalFold:
                    return icon.placement.normalized == .folded
                case .aggregatePanel:
                    return icon.placement.normalized == .aggregated
                }
            }
            .sorted { $0.preferredOrder < $1.preferredOrder }
    }

    var resolvedMode: MenuBarAggregationMode {
        guard Defaults[.menuBarAggregationEnabled] else { return .off }
        return Defaults[.menuBarAggregationMode]
    }

    var interferenceWarnings: [String] {
        let knownTools: [(name: String, bundleID: String)] = [
            ("Magnet", "com.crowdcafe.windowmagnet"),
            ("BetterTouchTool", "com.hegenberg.BetterTouchTool")
        ]
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return knownTools
            .filter { runningIDs.contains($0.bundleID) }
            .map(\.name)
    }

    func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard self?.resolvedMode != .off else { return }
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        refreshTask?.cancel()
        let task = Task.detached(priority: .utility) { [probe] in
            probe.scan()
        }
        refreshTask = task
        isRefreshing = true

        let result = await task.value
        guard generation == refreshGeneration else { return }
        accessibilityTrusted = AXIsProcessTrusted()
        screenCaptureTrusted = CGPreflightScreenCaptureAccess()
        lastReport = result.report
        cache = result.cache
        icons = mergeRules(with: result.report.icons)
        isRefreshing = false

        await refreshThumbnails(for: result.report.icons, generation: generation)
    }

    func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        openPrivacyPane()
    }

    func openPrivacyPane() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openScreenRecordingPane() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func click(_ icon: ManagedMenuBarIcon) {
        guard icon.placement.normalized != .alwaysHidden else {
            lastClickMessage = MenuBarAggregationCopy.text(.alwaysHiddenExplanation)
            return
        }

        let revealedByAX = interactionProxy.setHidden(false, icon: icon, cache: cache)
        let result = interactionProxy.click(icon: icon, cache: cache)
        switch result {
        case let .success(method, duration):
            let methodName = method == "CoordinateClick" ? MenuBarAggregationCopy.text(.coordinateClick) : MenuBarAggregationCopy.text(.axPress)
            lastClickMessage = "\(methodName) \(Int(duration * 1000))ms"
            scheduleRehide(for: icon, shouldWriteHidden: revealedByAX)
        case let .failed(reason, _):
            lastClickMessage = "\(MenuBarAggregationCopy.text(.clickFailed)): \(MenuBarAggregationCopy.diagnosticText(reason))"
            Task {
                await refresh()
            }
        }
    }

    func updatePlacement(iconID: String, placement: MenuBarIconPlacement) {
        var rules = Defaults[.menuBarIconRules]
        guard let index = rules.firstIndex(where: { $0.id == iconID }) else { return }
        rules[index].placement = placement
        Defaults[.menuBarIconRules] = rules
        icons = mergeRules(with: lastReport.icons)
    }

    func placement(for iconID: String) -> MenuBarIconPlacement {
        Defaults[.menuBarIconRules].first(where: { $0.id == iconID })?.placement ?? Defaults[.menuBarDefaultPlacement]
    }

    func updateTemporaryRevealDelay(iconID: String, delay: MenuBarRehideDelay) {
        var rules = Defaults[.menuBarIconRules]
        guard let index = rules.firstIndex(where: { $0.id == iconID }) else { return }
        rules[index].temporaryRevealDelay = delay.seconds
        Defaults[.menuBarIconRules] = rules
        icons = mergeRules(with: lastReport.icons)
    }

    func moveRule(iconID: String, direction: Int) {
        var rules = Defaults[.menuBarIconRules].sorted { $0.preferredOrder < $1.preferredOrder }
        guard
            let currentIndex = rules.firstIndex(where: { $0.id == iconID })
        else { return }

        let targetIndex = min(max(currentIndex + direction, 0), rules.count - 1)
        guard targetIndex != currentIndex else { return }

        let moved = rules.remove(at: currentIndex)
        rules.insert(moved, at: targetIndex)

        for index in rules.indices {
            rules[index].preferredOrder = index
        }

        Defaults[.menuBarIconRules] = rules
        icons = mergeRules(with: lastReport.icons)
    }

    private func mergeRules(with snapshots: [MenuBarIconSnapshot]) -> [ManagedMenuBarIcon] {
        var rules = Defaults[.menuBarIconRules]
        var changed = false
        var claimedRuleIndexes: Set<Int> = []
        var rulesBySnapshotID: [String: MenuBarIconRule] = [:]

        for snapshot in snapshots {
            if let index = matchingRuleIndex(for: snapshot, in: rules, claimedRuleIndexes: claimedRuleIndexes) {
                claimedRuleIndexes.insert(index)
                if rules[index].identity != snapshot.identity {
                    rules[index].identity = snapshot.identity
                    changed = true
                }
                rulesBySnapshotID[snapshot.id] = rules[index]
            } else {
                let rule = MenuBarIconRule.defaultRule(for: snapshot, order: rules.count)
                rules.append(rule)
                claimedRuleIndexes.insert(rules.count - 1)
                rulesBySnapshotID[snapshot.id] = rule
                changed = true
            }
        }

        if changed {
            Defaults[.menuBarIconRules] = rules
        }

        return snapshots.compactMap { snapshot in
            let rule = rulesBySnapshotID[snapshot.id]
            guard rule?.enabled ?? true else { return nil }
            return ManagedMenuBarIcon(
                snapshot: snapshot,
                placement: (rule?.placement ?? Defaults[.menuBarDefaultPlacement]).normalized,
                preferredOrder: rule?.preferredOrder ?? 0
            )
        }
        .sorted { $0.preferredOrder < $1.preferredOrder }
    }

    private func matchingRuleIndex(
        for snapshot: MenuBarIconSnapshot,
        in rules: [MenuBarIconRule],
        claimedRuleIndexes: Set<Int>
    ) -> Int? {
        if let exact = rules.indices.first(where: { !claimedRuleIndexes.contains($0) && rules[$0].id == snapshot.id }) {
            return exact
        }

        let legacyID = MenuBarExtrasProbe.legacyStableID(
            bundleID: snapshot.identity.bundleID,
            processID: pid_t(snapshot.identity.processID ?? 0),
            title: snapshot.identity.axTitle,
            role: snapshot.identity.role,
            frame: snapshot.identity.lastKnownFrame
        )
        if let legacy = rules.indices.first(where: { !claimedRuleIndexes.contains($0) && rules[$0].id == legacyID }) {
            return legacy
        }

        let compatible = rules.indices.filter { index in
            let identity = rules[index].identity
            return !claimedRuleIndexes.contains(index)
                && identity.bundleID == snapshot.identity.bundleID
                && identity.role == snapshot.identity.role
                && identity.frameFingerprint == snapshot.identity.frameFingerprint
        }
        return compatible.count == 1 ? compatible[0] : nil
    }

    private func refreshThumbnails(for snapshots: [MenuBarIconSnapshot], generation: Int) async {
        guard generation == refreshGeneration else { return }
        guard CGPreflightScreenCaptureAccess() else {
            guard generation == refreshGeneration else { return }
            screenCaptureTrusted = false
            thumbnails.removeAll()
            return
        }
        screenCaptureTrusted = true

        let captured = await Task.detached(priority: .utility) { [captureService] in
            var images: [String: NSImage] = [:]
            for snapshot in snapshots {
                if let image = captureService.captureIcon(for: snapshot) {
                    images[snapshot.id] = image
                }
            }
            return images
        }.value

        guard generation == refreshGeneration else { return }
        thumbnails = captured
    }

    private func scheduleRehide(for icon: ManagedMenuBarIcon, shouldWriteHidden: Bool) {
        let rule = Defaults[.menuBarIconRules].first(where: { $0.id == icon.id })
        let delay = rule?.temporaryRevealDelay ?? Defaults[.menuBarDefaultRehideDelay].seconds
        guard let delay else { return }

        if delay <= 0 {
            if shouldWriteHidden {
                _ = interactionProxy.setHidden(true, icon: icon, cache: cache)
            }
            lastClickMessage = "\(lastClickMessage ?? "") · \(MenuBarAggregationCopy.text(.rehideImmediate))"
            return
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            if shouldWriteHidden {
                _ = self.interactionProxy.setHidden(true, icon: icon, cache: self.cache)
            }
            self.lastClickMessage = MenuBarAggregationCopy.text(.rehideDelay) + ": \(Int(delay))s"
        }
    }
}

extension Defaults.Keys {
    static let menuBarAggregationEnabled = Key<Bool>("menuBarAggregationEnabled", default: false)
    static let menuBarAggregationShowTab = Key<Bool>("menuBarAggregationShowTab", default: true)
    static let menuBarAggregationLanguage = Key<MenuBarAggregationLanguage>("menuBarAggregationLanguage", default: .system)
    static let menuBarAggregationMode = Key<MenuBarAggregationMode>("menuBarAggregationMode", default: .aggregatePanel)
    static let menuBarTriggerIconStyle = Key<MenuBarTriggerIconStyle>("menuBarTriggerIconStyle", default: .boringNotch)
    static let menuBarPanelSpacing = Key<MenuBarPanelSpacing>("menuBarPanelSpacing", default: .regular)
    static let menuBarAggregationIconSize = Key<Double>("menuBarAggregationIconSize", default: 24)
    static let menuBarAggregationCloseAfterClick = Key<Bool>("menuBarAggregationCloseAfterClick", default: true)
    static let menuBarDefaultPlacement = Key<MenuBarIconPlacement>("menuBarDefaultPlacement", default: .aggregated)
    static let menuBarDefaultRehideDelay = Key<MenuBarRehideDelay>("menuBarDefaultRehideDelay", default: .fiveSeconds)
    static let menuBarIconRules = Key<[MenuBarIconRule]>("menuBarIconRules", default: [])
}
