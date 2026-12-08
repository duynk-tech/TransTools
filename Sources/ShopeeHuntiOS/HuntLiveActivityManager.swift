import Foundation
#if os(iOS) && canImport(ActivityKit)
import ActivityKit

public struct HuntCountdownAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var endTime: Date
        public var statusText: String
        public var maxTotalText: String

        public init(endTime: Date, statusText: String, maxTotalText: String) {
            self.endTime = endTime
            self.statusText = statusText
            self.maxTotalText = maxTotalText
        }
    }

    public var taskTitle: String

    public init(taskTitle: String) {
        self.taskTitle = taskTitle
    }
}

@MainActor
public final class HuntLiveActivityManager {
    public static let shared = HuntLiveActivityManager()
    private var currentActivity: Activity<HuntCountdownAttributes>?

    private init() {}

    public func startOrUpdate(taskTitle: String, targetDate: Date, maxTotalText: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard targetDate > Date() else { return }

        let state = HuntCountdownAttributes.ContentState(
            endTime: targetDate,
            statusText: "Đếm ngược săn sale",
            maxTotalText: maxTotalText
        )
        let content = ActivityContent(state: state, staleDate: targetDate.addingTimeInterval(60))

        if let existing = currentActivity {
            Task { await existing.update(content) }
            return
        }

        let attributes = HuntCountdownAttributes(taskTitle: taskTitle)
        currentActivity = try? Activity.request(attributes: attributes, content: content, pushType: nil)
    }

    public func endAll() async {
        guard let existing = currentActivity else { return }
        let finalState = HuntCountdownAttributes.ContentState(
            endTime: Date(),
            statusText: "Đã kết thúc",
            maxTotalText: ""
        )
        await existing.end(ActivityContent(state: finalState, staleDate: nil), dismissalPolicy: .immediate)
        currentActivity = nil
    }
}
#endif
