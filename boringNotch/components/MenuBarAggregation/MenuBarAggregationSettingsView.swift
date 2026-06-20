//
//  MenuBarAggregationSettingsView.swift
//  boringNotch
//

import Defaults
import SwiftUI

struct MenuBarAggregationSettingsView: View {
    @StateObject private var controller = MenuBarAggregationController.shared
    @Default(.menuBarAggregationEnabled) private var enabled
    @Default(.menuBarAggregationShowTab) private var showTab
    @Default(.menuBarAggregationLanguage) private var language
    @Default(.menuBarAggregationMode) private var mode
    @Default(.menuBarTriggerIconStyle) private var triggerIconStyle
    @Default(.menuBarPanelSpacing) private var panelSpacing
    @Default(.menuBarAggregationIconSize) private var iconSize
    @Default(.menuBarAggregationCloseAfterClick) private var closeAfterClick
    @Default(.menuBarDefaultPlacement) private var defaultPlacement
    @Default(.menuBarDefaultRehideDelay) private var defaultRehideDelay
    @State private var ruleFilter: MenuBarRuleFilter = .all

    private var copy = MenuBarAggregationCopy.self
    private var filteredIcons: [ManagedMenuBarIcon] {
        switch ruleFilter {
        case .all:
            controller.icons
        case .floatingPanel:
            controller.icons.filter { $0.placement.normalized == .aggregated }
        case .outside:
            controller.icons.filter { $0.placement.normalized == .visible }
        case .folded:
            controller.icons.filter { $0.placement.normalized == .folded }
        case .hidden:
            controller.icons.filter { $0.placement.normalized == .alwaysHidden }
        case .ignored:
            controller.icons.filter { $0.placement.normalized == .ignored }
        }
    }

    var body: some View {
        Form {
            Section {
                Defaults.Toggle(key: .menuBarAggregationEnabled) {
                    Text(copy.text(.enableAggregation))
                }
                .tint(.effectiveAccent)

                Defaults.Toggle(key: .menuBarAggregationShowTab) {
                    Text(copy.text(.showTab))
                }
                .tint(.effectiveAccent)
                .disabled(!enabled)

                Picker(copy.text(.language), selection: $language) {
                    ForEach(MenuBarAggregationLanguage.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }

                Picker(copy.text(.aggregationMode), selection: $mode) {
                    ForEach(MenuBarAggregationMode.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .disabled(!enabled)

                Picker(copy.text(.triggerIcon), selection: $triggerIconStyle) {
                    ForEach(MenuBarTriggerIconStyle.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .disabled(!enabled)

                HStack {
                    Text(copy.text(.triggerIcon))
                        .foregroundStyle(.secondary)
                    Spacer()
                    TriggerIconPreview(style: triggerIconStyle)
                }

                Picker(copy.text(.panelSpacing), selection: $panelSpacing) {
                    ForEach(MenuBarPanelSpacing.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .disabled(!enabled)

                Slider(value: $iconSize, in: 18...34, step: 1) {
                    Text(copy.text(.iconSize))
                } minimumValueLabel: {
                    Image(systemName: "minus.magnifyingglass")
                } maximumValueLabel: {
                    Image(systemName: "plus.magnifyingglass")
                }

                Defaults.Toggle(key: .menuBarAggregationCloseAfterClick) {
                    Text(copy.text(.closeAfterClick))
                }
                .tint(.effectiveAccent)

                Picker(copy.text(.rehideDelay), selection: $defaultRehideDelay) {
                    ForEach(MenuBarRehideDelay.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .disabled(!enabled)
            } header: {
                Text(copy.text(.menuBar))
            } footer: {
                Text(copy.text(.systemScopeWarning))
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(
                            controller.accessibilityTrusted ? copy.text(.available) : copy.text(.unavailable),
                            systemImage: controller.accessibilityTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(controller.accessibilityTrusted ? .green : .orange)

                        Spacer()

                        Button(copy.text(.openSettings)) {
                            controller.requestAccessibilityPermission()
                        }
                    }

                    HStack {
                        Label(
                            controller.screenCaptureTrusted ? copy.text(.available) : copy.text(.unavailable),
                            systemImage: controller.screenCaptureTrusted ? "checkmark.circle.fill" : "photo.badge.exclamationmark"
                        )
                        .foregroundStyle(controller.screenCaptureTrusted ? .green : .orange)

                        Text(copy.text(.screenRecordingOptional))
                            .foregroundStyle(.secondary)
                            .font(.caption)

                        Spacer()

                        Button(copy.text(.openScreenRecordingSettings)) {
                            controller.openScreenRecordingPane()
                        }
                    }
                }
            } header: {
                Text(copy.text(.permissionSection))
            }

            Section {
                Picker(copy.text(.defaultPlacement), selection: $defaultPlacement) {
                    ForEach(MenuBarIconPlacement.allCases) { placement in
                        Text(placement.destinationName).tag(placement)
                    }
                }

                Text(copy.text(.alwaysHiddenExplanation))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("\(copy.text(.lastScan)): \(Int(controller.lastReport.duration * 1000))ms")
                    Spacer()
                    Button {
                        Task { await controller.refresh() }
                    } label: {
                        Label(copy.text(.refresh), systemImage: "arrow.clockwise")
                    }
                    .disabled(controller.isRefreshing || !enabled)
                }

                if !controller.lastReport.failures.isEmpty {
                    DisclosureGroup(copy.text(.failures)) {
                        ForEach(controller.lastReport.failures, id: \.self) { failure in
                            Text(MenuBarAggregationCopy.diagnosticText(failure))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(copy.text(.rules))
            } footer: {
                Text(copy.text(.featureScope))
            }

            if !controller.interferenceWarnings.isEmpty {
                Section {
                    Label(copy.text(.interferenceWarning), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    ForEach(controller.interferenceWarnings, id: \.self) { appName in
                        Text(appName)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(copy.text(.interferenceSection))
                }
            }

            if controller.icons.isEmpty {
                Section {
                    Text(copy.text(.noItemsHint))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Picker(copy.text(.filter), selection: $ruleFilter) {
                        ForEach(MenuBarRuleFilter.allCases) { filter in
                            Text(filter.displayName).tag(filter)
                        }
                    }
                    .pickerStyle(.menu)

                    PlacementSummaryBar(icons: controller.icons)

                    if filteredIcons.isEmpty {
                        Text(copy.text(.emptyFilter))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredIcons) { icon in
                            MenuBarIconRuleRow(icon: icon, controller: controller)
                        }
                    }
                } header: {
                    Text(copy.text(.managementTitle))
                } footer: {
                    Text(copy.text(.managementHint))
                }
            }
        }
        .formStyle(.grouped)
        .task {
            guard enabled else { return }
            await controller.refresh()
        }
        .onChange(of: enabled) {
            Task { await controller.refresh() }
        }
    }
}

private enum MenuBarRuleFilter: String, CaseIterable, Identifiable {
    case all
    case floatingPanel
    case outside
    case folded
    case hidden
    case ignored

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all: MenuBarAggregationCopy.text(.filterAll)
        case .floatingPanel: MenuBarAggregationCopy.text(.filterFloating)
        case .outside: MenuBarAggregationCopy.text(.filterOutside)
        case .folded: MenuBarAggregationCopy.text(.filterFolded)
        case .hidden: MenuBarAggregationCopy.text(.filterHidden)
        case .ignored: MenuBarAggregationCopy.text(.filterIgnored)
        }
    }
}

private struct TriggerIconPreview: View {
    let style: MenuBarTriggerIconStyle

    var body: some View {
        Image(systemName: style.symbolName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.primary.opacity(style == .transparent ? 0.12 : 0.82))
            .frame(width: 34, height: 24)
            .background(.thinMaterial, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
            .help(style.displayName)
    }
}

private struct PlacementSummaryBar: View {
    let icons: [ManagedMenuBarIcon]

    var body: some View {
        HStack(spacing: 8) {
            summary(.placementAggregated, placement: .aggregated)
            summary(.placementVisible, placement: .visible)
            summary(.placementFolded, placement: .folded)
            summary(.placementAlwaysHidden, placement: .alwaysHidden)
            summary(.placementIgnored, placement: .ignored)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func summary(_ key: MenuBarAggregationCopy.Key, placement: MenuBarIconPlacement) -> some View {
        let count = icons.filter { $0.placement.normalized == placement }.count
        return Label("\(MenuBarAggregationCopy.text(key)) \(count)", systemImage: iconName(for: placement))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func iconName(for placement: MenuBarIconPlacement) -> String {
        switch placement.normalized {
        case .visible: "menubar.rectangle"
        case .folded: "rectangle.compress.vertical"
        case .aggregated: "square.grid.2x2"
        case .alwaysHidden: "eye.slash"
        case .ignored: "minus.circle"
        case .proxied: "square.grid.2x2"
        case .unavailable: "exclamationmark.triangle"
        }
    }
}

private struct MenuBarIconRuleRow: View {
    let icon: ManagedMenuBarIcon
    @ObservedObject var controller: MenuBarAggregationController

    @State private var placement: MenuBarIconPlacement
    @State private var rehideDelay: MenuBarRehideDelay

    init(icon: ManagedMenuBarIcon, controller: MenuBarAggregationController) {
        self.icon = icon
        self.controller = controller
        _placement = State(initialValue: icon.placement)
        let seconds = Defaults[.menuBarIconRules].first(where: { $0.id == icon.id })?.temporaryRevealDelay
        _rehideDelay = State(initialValue: Self.delay(for: seconds))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                iconPreview

                VStack(alignment: .leading, spacing: 3) {
                    Text(icon.snapshot.ownerName ?? icon.snapshot.identity.axTitle ?? MenuBarAggregationCopy.text(.menuBarItem))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        capabilityLabel(.capabilityFrame, enabled: icon.snapshot.capabilities.hasFrame)
                        capabilityLabel(.capabilityAXPress, enabled: icon.snapshot.capabilities.supportsAXPress)
                        capabilityLabel(.capabilityCoordinate, enabled: icon.snapshot.capabilities.supportsCoordinateClick)
                        capabilityLabel(.capabilityWritable, enabled: icon.snapshot.capabilities.supportsVisibilityWrite)
                    }
                }

                Spacer()

                HStack(spacing: 5) {
                    Button {
                        controller.moveRule(iconID: icon.id, direction: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.plain)
                    .help(MenuBarAggregationCopy.text(.moveEarlier))

                    Button {
                        controller.moveRule(iconID: icon.id, direction: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.plain)
                    .help(MenuBarAggregationCopy.text(.moveLater))
                }
            }

            Picker(MenuBarAggregationCopy.text(.placementDestination), selection: $placement) {
                ForEach(MenuBarIconPlacement.allCases) { placement in
                    Text(placement.destinationName).tag(placement)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: placement) {
                controller.updatePlacement(iconID: icon.id, placement: placement)
            }

            HStack {
                Text(placement.detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker(MenuBarAggregationCopy.text(.rehideDelay), selection: $rehideDelay) {
                    ForEach(MenuBarRehideDelay.allCases) { delay in
                        Text(delay.displayName).tag(delay)
                    }
                }
                .labelsHidden()
                .frame(width: 142)
                .disabled(placement.normalized == .alwaysHidden || placement.normalized == .ignored)
                .onChange(of: rehideDelay) {
                    controller.updateTemporaryRevealDelay(iconID: icon.id, delay: rehideDelay)
                }
            }
        }
        .padding(.vertical, 6)
        .onChange(of: icon.placement) {
            placement = icon.placement
            let seconds = Defaults[.menuBarIconRules].first(where: { $0.id == icon.id })?.temporaryRevealDelay
            rehideDelay = Self.delay(for: seconds)
        }
    }

    private static func delay(for seconds: TimeInterval?) -> MenuBarRehideDelay {
        switch seconds {
        case .some(0): .immediate
        case .some(3): .threeSeconds
        case .some(5): .fiveSeconds
        case .some(10): .tenSeconds
        case .none: Defaults[.menuBarDefaultRehideDelay]
        default: .manual
        }
    }

    private var iconPreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .frame(width: 30, height: 30)

            if let image = controller.thumbnails[icon.id] {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "app.dashed")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func capabilityLabel(_ key: MenuBarAggregationCopy.Key, enabled: Bool) -> some View {
        Text(MenuBarAggregationCopy.text(key))
            .font(.caption2)
            .foregroundStyle(enabled ? .secondary : .tertiary)
    }
}
