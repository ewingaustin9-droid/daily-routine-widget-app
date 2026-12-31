import CoreFoundation
import DailyCore
import Foundation
import UserNotifications
import WidgetKit

/// The one place that knows where data lives and how the two processes tell each other about it.
enum SharedStore {
    static let changed = "com.daily.store-changed"

    /// Set by `APP_GROUP_ID` in Config/Daily.xcconfig. `ALTAppGroups` is written by sideloading
    /// tools that must rename the group to match the Apple ID they sign with.
    static var groupIDs: [String] {
        let info = Bundle.main.infoDictionary ?? [:]
        return (info["ALTAppGroups"] as? [String] ?? []) + [info["AppGroupID"] as? String].compactMap { $0 }
    }

    static func open() throws -> Store {
        for id in groupIDs {
            if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
                return Store(url: folder.appendingPathComponent("daily.sqlite"))
            }
        }
        // Falling back to private storage would silently split the app from its widget.
        throw StoreError("""
            The shared App Group is not available. Check that the app and the widget are both \
            signed with the App Group \(groupIDs.last ?? "(none)").
            """)
    }

    /// Redraws every widget and tells the app, if it is running, to reload.
    static func announceChange() {
        WidgetCenter.shared.reloadAllTimelines()
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(changed as CFString), nil, nil, true)
    }
}

enum DeepLink: Equatable {
    case today
    case add(routine: UUID?)
    case task(UUID)

    static let scheme = "dailyroutine"

    var url: URL {
        switch self {
        case .today: URL(string: "\(Self.scheme)://today")!
        case .add(let routine): URL(string: "\(Self.scheme)://add/\(routine?.uuidString ?? "")")!
        case .task(let id): URL(string: "\(Self.scheme)://task/\(id.uuidString)")!
        }
    }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        let id = UUID(uuidString: url.lastPathComponent)
        switch (url.host(), id) {
        case ("today", _): self = .today
        case ("add", _): self = .add(routine: id)
        case ("task", let id?): self = .task(id)
        default: return nil
        }
    }
}
