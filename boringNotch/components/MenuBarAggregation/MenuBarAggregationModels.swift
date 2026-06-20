//
//  MenuBarAggregationModels.swift
//  boringNotch
//

import ApplicationServices
import CoreGraphics
import Defaults
import Foundation

enum MenuBarAggregationLanguage: String, CaseIterable, Identifiable, Defaults.Serializable {
    case system
    case zhHans
    case english

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "System"
        case .zhHans: "中文"
        case .english: "English"
        }
    }
}

enum MenuBarAggregationMode: String, Codable, CaseIterable, Identifiable, Defaults.Serializable {
    case off
    case normalFold
    case aggregatePanel

    var id: String { rawValue }
}

enum MenuBarTriggerIconStyle: String, Codable, CaseIterable, Identifiable, Defaults.Serializable {
    case boringNotch
    case chevron
    case dots
    case compactBar
    case transparent

    var id: String { rawValue }
}

enum MenuBarPanelSpacing: String, Codable, CaseIterable, Identifiable, Defaults.Serializable {
    case comfortable
    case regular
    case compact
    case minimal

    var id: String { rawValue }

    var gridSpacing: CGFloat {
        switch self {
        case .comfortable: 14
        case .regular: 10
        case .compact: 7
        case .minimal: 4
        }
    }

    var cellPadding: CGFloat {
        switch self {
        case .comfortable: 16
        case .regular: 14
        case .compact: 10
        case .minimal: 8
        }
    }
}

enum MenuBarRehideDelay: String, Codable, CaseIterable, Identifiable, Defaults.Serializable {
    case immediate
    case threeSeconds
    case fiveSeconds
    case tenSeconds
    case manual

    var id: String { rawValue }

    var seconds: TimeInterval? {
        switch self {
        case .immediate: 0
        case .threeSeconds: 3
        case .fiveSeconds: 5
        case .tenSeconds: 10
        case .manual: nil
        }
    }
}

enum MenuBarIconPlacement: String, Codable, CaseIterable, Identifiable, Defaults.Serializable {
    case visible
    case folded
    case aggregated
    case alwaysHidden
    case proxied
    case ignored
    case unavailable

    static var allCases: [MenuBarIconPlacement] {
        [.visible, .folded, .aggregated, .alwaysHidden, .ignored]
    }

    var id: String { rawValue }

    var normalized: MenuBarIconPlacement {
        self == .proxied ? .aggregated : self
    }
}

struct MenuBarIconIdentity: Codable, Hashable {
    var stableID: String
    var bundleID: String?
    var processID: Int32?
    var axIdentifier: String?
    var axTitle: String?
    var role: String
    var lastKnownFrame: CGRect?
    var frameFingerprint: String?
    var firstSeenAt: Date?
    var lastSeenAt: Date?
}

struct MenuBarIconCapabilities: Codable, Equatable {
    var discoverable: Bool
    var hasFrame: Bool
    var supportsAXPress: Bool
    var supportsCoordinateClick: Bool
    var supportsVisibilityWrite: Bool
    var supportsPositionWrite: Bool
}

struct MenuBarIconRule: Codable, Identifiable, Equatable, Defaults.Serializable {
    var identity: MenuBarIconIdentity
    var placement: MenuBarIconPlacement
    var preferredOrder: Int
    var enabled: Bool
    var temporaryRevealDelay: TimeInterval?

    var id: String { identity.stableID }

    static func defaultRule(for snapshot: MenuBarIconSnapshot, order: Int) -> MenuBarIconRule {
        MenuBarIconRule(
            identity: snapshot.identity,
            placement: .aggregated,
            preferredOrder: order,
            enabled: true,
            temporaryRevealDelay: nil
        )
    }
}

struct MenuBarIconSnapshot: Identifiable, Equatable {
    var identity: MenuBarIconIdentity
    var capabilities: MenuBarIconCapabilities
    var ownerName: String?
    var isAvailable: Bool
    var diagnostics: [String]

    var id: String { identity.stableID }
}

struct ManagedMenuBarIcon: Identifiable, Equatable {
    var snapshot: MenuBarIconSnapshot
    var placement: MenuBarIconPlacement
    var preferredOrder: Int

    var id: String { snapshot.id }
}

struct ProbeReport {
    var icons: [MenuBarIconSnapshot]
    var duration: TimeInterval
    var failures: [String]
}

final class AXElementHandle: @unchecked Sendable {
    let element: AXUIElement
    let identity: MenuBarIconIdentity

    init(element: AXUIElement, identity: MenuBarIconIdentity) {
        self.element = element
        self.identity = identity
    }
}

struct ProbeCache {
    var handlesByStableID: [String: AXElementHandle] = [:]
}

enum MenuBarProxyClickResult: Equatable {
    case success(method: String, duration: TimeInterval)
    case failed(reason: String, duration: TimeInterval)
}

struct MenuBarAggregationCopy {
    static func text(_ key: Key, language: MenuBarAggregationLanguage = Defaults[.menuBarAggregationLanguage]) -> String {
        switch resolvedLanguage(language) {
        case .zhHans:
            zh[key] ?? english[key] ?? key.rawValue
        case .english:
            english[key] ?? key.rawValue
        case .system:
            english[key] ?? key.rawValue
        }
    }

    static func diagnosticText(_ code: String, language: MenuBarAggregationLanguage = Defaults[.menuBarAggregationLanguage]) -> String {
        let missingAXPressPrefix = "missingAXPress:"
        if code.hasPrefix(missingAXPressPrefix) {
            let ownerName = String(code.dropFirst(missingAXPressPrefix.count))
            return String(format: text(.diagnosticMissingAXPress, language: language), ownerName)
        }

        switch code {
        case "accessibilityPermissionMissing":
            return text(.diagnosticAccessibilityMissing, language: language)
        case "screenCapturePermissionMissing":
            return text(.diagnosticScreenCaptureMissing, language: language)
        case "noAXActionsExposed":
            return text(.diagnosticNoAXActions, language: language)
        case "unsupportedElement":
            return text(.diagnosticUnsupportedElement, language: language)
        default:
            return code
        }
    }

    private static func resolvedLanguage(_ language: MenuBarAggregationLanguage) -> MenuBarAggregationLanguage {
        guard language == .system else { return language }
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
        return preferred.hasPrefix("zh") ? .zhHans : .english
    }

    enum Key: String {
        case menuBar = "Menu Bar"
        case menuBarItems = "Menu bar items"
        case menuBarItem = "Menu bar item"
        case managementTitle = "Status item destinations"
        case managementHint = "Choose where each status item should live: in the KX Bar floating panel, outside in the system menu bar, folded, hidden, or ignored."
        case filter = "Filter"
        case filterAll = "All"
        case filterFloating = "Floating panel"
        case filterOutside = "Outside"
        case filterFolded = "Filter folded"
        case filterHidden = "Hidden"
        case filterIgnored = "Filter ignored"
        case emptyFilter = "No items in this group."
        case aggregationMode = "Mode"
        case modeOff = "Off"
        case modeNormalFold = "Normal fold"
        case modeAggregatePanel = "Aggregation panel"
        case triggerIcon = "Trigger icon"
        case triggerBoringNotch = "boring.notch"
        case triggerChevron = "Chevron"
        case triggerDots = "Dots"
        case triggerCompactBar = "Compact bar"
        case triggerTransparent = "Transparent"
        case panelSpacing = "Panel spacing"
        case spacingComfortable = "Comfortable"
        case spacingRegular = "Regular"
        case spacingCompact = "Compact"
        case spacingMinimal = "Minimal"
        case rehideDelay = "Hide again"
        case rehideImmediate = "Immediately"
        case rehideThree = "After 3 seconds"
        case rehideFive = "After 5 seconds"
        case rehideTen = "After 10 seconds"
        case rehideManual = "Manually"
        case moveEarlier = "Move earlier"
        case moveLater = "Move later"
        case refresh = "Refresh"
        case accessibilityRequired = "Accessibility permission is required."
        case screenRecordingOptional = "Screen Recording is optional for thumbnails."
        case openSettings = "Open Settings"
        case openScreenRecordingSettings = "Open Screen Recording"
        case noItems = "No menu bar extras found."
        case noItemsHint = "Only status-bar extras are scanned. Ordinary app menus are intentionally ignored."
        case clickFailed = "Click failed"
        case axPress = "Click method AXPress"
        case coordinateClick = "Click method coordinate"
        case enableAggregation = "Enable menu bar aggregation"
        case showTab = "Show Menu Bar tab in the notch"
        case language = "Language"
        case iconSize = "Icon size"
        case closeAfterClick = "Close after click"
        case rules = "Rules"
        case defaultPlacement = "Default placement"
        case placementDestination = "Destination"
        case placementVisible = "Visible"
        case placementFolded = "Folded"
        case placementAggregated = "Aggregated"
        case placementAlwaysHidden = "Always hidden"
        case placementProxied = "Proxy"
        case placementIgnored = "Ignored"
        case placementUnavailable = "Placement unavailable"
        case placementDetailVisible = "Leave this item outside KX Bar in the system menu bar."
        case placementDetailFolded = "Show this item only when the normal fold mode is active."
        case placementDetailAggregated = "Put this item in the KX Bar floating panel."
        case placementDetailAlwaysHidden = "Do not show this item in KX Bar panels or proxy clicks."
        case placementDetailIgnored = "Keep this item discovered but unmanaged by KX Bar."
        case capabilityAXPress = "AXPress"
        case capabilityCoordinate = "Coordinate"
        case capabilityFrame = "Frame"
        case capabilityWritable = "Writable"
        case permissionSection = "Permissions"
        case featureScope = "KX Bar order and spacing affect KX Bar panels. System menu bar order still uses macOS Command-drag."
        case lastScan = "Last scan"
        case failures = "Failures"
        case unavailable = "Unavailable"
        case available = "Available"
        case alwaysHiddenExplanation = "Always hidden items are excluded from KX Bar panels and click proxy."
        case systemScopeWarning = "System menu bar hiding, spacing, and ordering are best-effort automation and may not work for every app."
        case interferenceSection = "Interference"
        case interferenceWarning = "Some pointer or window tools can interfere with menu bar customization."
        case diagnosticAccessibilityMissing = "Accessibility permission is missing."
        case diagnosticScreenCaptureMissing = "Screen Recording permission is missing."
        case diagnosticMissingAXPress = "%@ does not expose AXPress."
        case diagnosticNoAXActions = "No AX actions are exposed."
        case diagnosticUnsupportedElement = "This item cannot be clicked by proxy."
    }

    private static let english: [Key: String] = [
        .menuBar: "Menu Bar",
        .menuBarItems: "Menu bar items",
        .menuBarItem: "Menu bar item",
        .managementTitle: "Status item destinations",
        .managementHint: "Choose where each status item should live: in the KX Bar floating panel, outside in the system menu bar, folded, hidden, or ignored.",
        .filter: "Filter",
        .filterAll: "All",
        .filterFloating: "Floating panel",
        .filterOutside: "Outside",
        .filterFolded: "Folded",
        .filterHidden: "Hidden",
        .filterIgnored: "Ignored",
        .emptyFilter: "No items in this group.",
        .aggregationMode: "Mode",
        .modeOff: "Off",
        .modeNormalFold: "Normal fold",
        .modeAggregatePanel: "Aggregation panel",
        .triggerIcon: "Trigger icon",
        .triggerBoringNotch: "boring.notch",
        .triggerChevron: "Chevron",
        .triggerDots: "Dots",
        .triggerCompactBar: "Compact bar",
        .triggerTransparent: "Transparent",
        .panelSpacing: "Panel spacing",
        .spacingComfortable: "Comfortable",
        .spacingRegular: "Regular",
        .spacingCompact: "Compact",
        .spacingMinimal: "Minimal",
        .rehideDelay: "Hide again",
        .rehideImmediate: "Immediately",
        .rehideThree: "After 3 seconds",
        .rehideFive: "After 5 seconds",
        .rehideTen: "After 10 seconds",
        .rehideManual: "Manually",
        .moveEarlier: "Move earlier",
        .moveLater: "Move later",
        .refresh: "Refresh",
        .accessibilityRequired: "Accessibility permission is required.",
        .screenRecordingOptional: "Screen Recording is optional for thumbnails.",
        .openSettings: "Open Settings",
        .openScreenRecordingSettings: "Open Screen Recording",
        .noItems: "No menu bar extras found.",
        .noItemsHint: "Only status-bar extras are scanned. Ordinary app menus are intentionally ignored.",
        .clickFailed: "Click failed",
        .axPress: "AXPress",
        .coordinateClick: "Coordinate click",
        .enableAggregation: "Enable menu bar aggregation",
        .showTab: "Show Menu Bar tab in the notch",
        .language: "Language",
        .iconSize: "Icon size",
        .closeAfterClick: "Close after click",
        .rules: "Rules",
        .defaultPlacement: "Default placement",
        .placementDestination: "Destination",
        .placementVisible: "Visible",
        .placementFolded: "Folded",
        .placementAggregated: "Aggregated",
        .placementAlwaysHidden: "Always hidden",
        .placementProxied: "Proxy",
        .placementIgnored: "Ignored",
        .placementUnavailable: "Unavailable",
        .placementDetailVisible: "Leave this item outside KX Bar in the system menu bar.",
        .placementDetailFolded: "Show this item only when the normal fold mode is active.",
        .placementDetailAggregated: "Put this item in the KX Bar floating panel.",
        .placementDetailAlwaysHidden: "Do not show this item in KX Bar panels or proxy clicks.",
        .placementDetailIgnored: "Keep this item discovered but unmanaged by KX Bar.",
        .capabilityAXPress: "AXPress",
        .capabilityCoordinate: "Coordinate",
        .capabilityFrame: "Frame",
        .capabilityWritable: "Writable",
        .permissionSection: "Permissions",
        .featureScope: "KX Bar order and spacing affect KX Bar panels. System menu bar order still uses macOS Command-drag.",
        .lastScan: "Last scan",
        .failures: "Failures",
        .unavailable: "Unavailable",
        .available: "Available",
        .alwaysHiddenExplanation: "Always hidden items are excluded from KX Bar panels and click proxy.",
        .systemScopeWarning: "System menu bar hiding, spacing, and ordering are best-effort automation and may not work for every app.",
        .interferenceSection: "Interference",
        .interferenceWarning: "Some pointer or window tools can interfere with menu bar customization.",
        .diagnosticAccessibilityMissing: "Accessibility permission is missing.",
        .diagnosticScreenCaptureMissing: "Screen Recording permission is missing.",
        .diagnosticMissingAXPress: "%@ does not expose AXPress.",
        .diagnosticNoAXActions: "No AX actions are exposed.",
        .diagnosticUnsupportedElement: "This item cannot be clicked by proxy."
    ]

    private static let zh: [Key: String] = [
        .menuBar: "菜单栏",
        .menuBarItems: "菜单栏项目",
        .menuBarItem: "菜单栏项目",
        .managementTitle: "状态栏项目去向",
        .managementHint: "给每个状态栏项目选择去向：放进 KX Bar 浮窗、留在系统菜单栏外面、折叠、隐藏或忽略。",
        .filter: "筛选",
        .filterAll: "全部",
        .filterFloating: "浮窗",
        .filterOutside: "外面",
        .filterFolded: "折叠",
        .filterHidden: "隐藏",
        .filterIgnored: "忽略",
        .emptyFilter: "这个分组里暂无项目。",
        .aggregationMode: "模式",
        .modeOff: "关闭",
        .modeNormalFold: "普通折叠",
        .modeAggregatePanel: "聚合浮窗",
        .triggerIcon: "触发图标",
        .triggerBoringNotch: "boring.notch",
        .triggerChevron: "箭头",
        .triggerDots: "圆点",
        .triggerCompactBar: "短横",
        .triggerTransparent: "透明",
        .panelSpacing: "面板间距",
        .spacingComfortable: "舒适",
        .spacingRegular: "默认",
        .spacingCompact: "紧凑",
        .spacingMinimal: "极简",
        .rehideDelay: "再次隐藏",
        .rehideImmediate: "立即",
        .rehideThree: "3 秒后",
        .rehideFive: "5 秒后",
        .rehideTen: "10 秒后",
        .rehideManual: "手动",
        .moveEarlier: "前移",
        .moveLater: "后移",
        .refresh: "刷新",
        .accessibilityRequired: "需要辅助功能权限。",
        .screenRecordingOptional: "屏幕录制权限仅用于图标缩略图，可选。",
        .openSettings: "打开设置",
        .openScreenRecordingSettings: "打开屏幕录制",
        .noItems: "没有发现菜单栏状态图标。",
        .noItemsHint: "这里只扫描状态栏 Extras，普通应用菜单会被刻意忽略。",
        .clickFailed: "点击失败",
        .axPress: "AXPress",
        .coordinateClick: "坐标点击",
        .enableAggregation: "启用菜单栏聚合",
        .showTab: "在刘海中显示菜单栏页签",
        .language: "语言",
        .iconSize: "图标大小",
        .closeAfterClick: "点击后关闭",
        .rules: "规则",
        .defaultPlacement: "默认状态",
        .placementDestination: "去向",
        .placementVisible: "显示",
        .placementFolded: "折叠",
        .placementAggregated: "聚合",
        .placementAlwaysHidden: "始终隐藏",
        .placementProxied: "代理",
        .placementIgnored: "忽略",
        .placementUnavailable: "不可用",
        .placementDetailVisible: "留在系统菜单栏外面，不放入 KX Bar 浮窗。",
        .placementDetailFolded: "仅在普通折叠模式下显示。",
        .placementDetailAggregated: "放进 KX Bar 聚合浮窗里。",
        .placementDetailAlwaysHidden: "不显示在 KX Bar 面板里，也不执行代理点击。",
        .placementDetailIgnored: "仍可被发现，但 KX Bar 不管理它。",
        .capabilityAXPress: "AXPress",
        .capabilityCoordinate: "坐标",
        .capabilityFrame: "位置",
        .capabilityWritable: "可写",
        .permissionSection: "权限",
        .featureScope: "KX Bar 的排序和间距作用于 KX Bar 面板；系统菜单栏顺序仍使用 macOS 的 Command 拖动。",
        .lastScan: "上次扫描",
        .failures: "失败",
        .unavailable: "不可用",
        .available: "可用",
        .alwaysHiddenExplanation: "始终隐藏的项目不会出现在 KX Bar 面板中，也不会执行代理点击。",
        .systemScopeWarning: "系统菜单栏隐藏、间距和排序属于尽力而为的自动化，不保证适用于所有 App。",
        .interferenceSection: "干扰检查",
        .interferenceWarning: "部分鼠标、窗口或划词工具可能会干扰菜单栏自定义。",
        .diagnosticAccessibilityMissing: "缺少辅助功能权限。",
        .diagnosticScreenCaptureMissing: "缺少屏幕录制权限。",
        .diagnosticMissingAXPress: "%@ 没有暴露 AXPress 动作。",
        .diagnosticNoAXActions: "没有暴露可用的辅助功能动作。",
        .diagnosticUnsupportedElement: "这个项目无法通过代理点击。"
    ]
}

extension MenuBarIconPlacement {
    var displayName: String {
        switch normalized {
        case .visible: MenuBarAggregationCopy.text(.placementVisible)
        case .folded: MenuBarAggregationCopy.text(.placementFolded)
        case .aggregated: MenuBarAggregationCopy.text(.placementAggregated)
        case .alwaysHidden: MenuBarAggregationCopy.text(.placementAlwaysHidden)
        case .proxied: MenuBarAggregationCopy.text(.placementProxied)
        case .ignored: MenuBarAggregationCopy.text(.placementIgnored)
        case .unavailable: MenuBarAggregationCopy.text(.placementUnavailable)
        }
    }

    var destinationName: String {
        switch normalized {
        case .visible: MenuBarAggregationCopy.text(.filterOutside)
        case .folded: MenuBarAggregationCopy.text(.filterFolded)
        case .aggregated: MenuBarAggregationCopy.text(.filterFloating)
        case .alwaysHidden: MenuBarAggregationCopy.text(.filterHidden)
        case .proxied: MenuBarAggregationCopy.text(.filterFloating)
        case .ignored: MenuBarAggregationCopy.text(.filterIgnored)
        case .unavailable: MenuBarAggregationCopy.text(.placementUnavailable)
        }
    }

    var detailText: String {
        switch normalized {
        case .visible: MenuBarAggregationCopy.text(.placementDetailVisible)
        case .folded: MenuBarAggregationCopy.text(.placementDetailFolded)
        case .aggregated: MenuBarAggregationCopy.text(.placementDetailAggregated)
        case .alwaysHidden: MenuBarAggregationCopy.text(.placementDetailAlwaysHidden)
        case .proxied: MenuBarAggregationCopy.text(.placementDetailAggregated)
        case .ignored: MenuBarAggregationCopy.text(.placementDetailIgnored)
        case .unavailable: MenuBarAggregationCopy.text(.placementUnavailable)
        }
    }
}

extension MenuBarAggregationMode {
    var displayName: String {
        switch self {
        case .off: MenuBarAggregationCopy.text(.modeOff)
        case .normalFold: MenuBarAggregationCopy.text(.modeNormalFold)
        case .aggregatePanel: MenuBarAggregationCopy.text(.modeAggregatePanel)
        }
    }
}

extension MenuBarTriggerIconStyle {
    var displayName: String {
        switch self {
        case .boringNotch: MenuBarAggregationCopy.text(.triggerBoringNotch)
        case .chevron: MenuBarAggregationCopy.text(.triggerChevron)
        case .dots: MenuBarAggregationCopy.text(.triggerDots)
        case .compactBar: MenuBarAggregationCopy.text(.triggerCompactBar)
        case .transparent: MenuBarAggregationCopy.text(.triggerTransparent)
        }
    }

    var symbolName: String {
        switch self {
        case .boringNotch: "menubar.rectangle"
        case .chevron: "chevron.down"
        case .dots: "ellipsis"
        case .compactBar: "rectangle.compress.vertical"
        case .transparent: "circle"
        }
    }
}

extension MenuBarPanelSpacing {
    var displayName: String {
        switch self {
        case .comfortable: MenuBarAggregationCopy.text(.spacingComfortable)
        case .regular: MenuBarAggregationCopy.text(.spacingRegular)
        case .compact: MenuBarAggregationCopy.text(.spacingCompact)
        case .minimal: MenuBarAggregationCopy.text(.spacingMinimal)
        }
    }
}

extension MenuBarRehideDelay {
    var displayName: String {
        switch self {
        case .immediate: MenuBarAggregationCopy.text(.rehideImmediate)
        case .threeSeconds: MenuBarAggregationCopy.text(.rehideThree)
        case .fiveSeconds: MenuBarAggregationCopy.text(.rehideFive)
        case .tenSeconds: MenuBarAggregationCopy.text(.rehideTen)
        case .manual: MenuBarAggregationCopy.text(.rehideManual)
        }
    }
}
