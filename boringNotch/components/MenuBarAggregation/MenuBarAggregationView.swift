//
//  MenuBarAggregationView.swift
//  boringNotch
//

import Defaults
import SwiftUI

struct MenuBarAggregationView: View {
    @EnvironmentObject var vm: BoringViewModel
    @StateObject private var controller = MenuBarAggregationController.shared
    @Default(.menuBarAggregationMode) private var mode
    @Default(.menuBarPanelSpacing) private var panelSpacing
    @Default(.menuBarAggregationIconSize) private var iconSize
    @Default(.menuBarAggregationCloseAfterClick) private var closeAfterClick

    private var copy = MenuBarAggregationCopy.self

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if !controller.accessibilityTrusted {
                permissionView
            } else if controller.activePanelIcons.isEmpty {
                emptyView
            } else {
                iconGrid
            }

            if let message = controller.lastClickMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        }
        .task {
            guard controller.resolvedMode != .off else { return }
            await controller.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(headerTitle, systemImage: "menubar.rectangle")
                .font(.headline)

            Spacer()

            Button {
                Task { await controller.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .help(copy.text(.refresh))
            .disabled(controller.isRefreshing)
        }
    }

    private var headerTitle: String {
        switch controller.resolvedMode {
        case .off: copy.text(.menuBarItems)
        case .normalFold: MenuBarAggregationMode.normalFold.displayName
        case .aggregatePanel: MenuBarAggregationMode.aggregatePanel.displayName
        }
    }

    private var permissionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(copy.text(.accessibilityRequired), systemImage: "hand.raised.fill")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button {
                controller.requestAccessibilityPermission()
            } label: {
                Label(copy.text(.openSettings), systemImage: "gear")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(copy.text(.noItems))
                .font(.callout)
            Text(copy.text(.noItemsHint))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var iconGrid: some View {
        let columns = [
            GridItem(
                .adaptive(minimum: max(38, iconSize + panelSpacing.cellPadding), maximum: max(48, iconSize + panelSpacing.cellPadding + 8)),
                spacing: panelSpacing.gridSpacing
            )
        ]

        return ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: panelSpacing.gridSpacing) {
                ForEach(controller.activePanelIcons) { icon in
                    Button {
                        controller.click(icon)
                        if closeAfterClick {
                            vm.close()
                        }
                    } label: {
                        iconContent(icon)
                    }
                    .buttonStyle(.plain)
                    .help(icon.snapshot.ownerName ?? icon.snapshot.identity.axTitle ?? copy.text(.menuBar))
                    .disabled(icon.placement.normalized == .alwaysHidden)
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func iconContent(_ icon: ManagedMenuBarIcon) -> some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.thinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(.white.opacity(0.10), lineWidth: 1)
                    }
                    .frame(width: iconSize + 14, height: iconSize + 14)

                if let image = controller.thumbnails[icon.id] {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: iconSize, height: iconSize)
                } else {
                    Image(systemName: "app.dashed")
                        .font(.system(size: max(14, iconSize * 0.68), weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: iconSize, height: iconSize)
                }
            }

            Text(icon.snapshot.ownerName ?? icon.snapshot.identity.axTitle ?? "")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: max(46, iconSize + 24))
        }
        .contentShape(Rectangle())
    }
}
