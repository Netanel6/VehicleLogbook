import Observation
import StarterCore
import SwiftUI
import UIKit
import UserNotifications

@main
@MainActor
struct VehicleLogbookApp: App {
    @UIApplicationDelegateAdaptor(ShiftReminderDelegate.self) private var reminderDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: ShiftDriverModel
    private let serviceRepository: (any ServiceEventsRepository)?

    init() {
        let repository = try? FirebaseShiftDriver.connect()
        _model = State(initialValue: ShiftDriverModel(repository: repository))
        serviceRepository = repository
    }

    var body: some Scene {
        WindowGroup {
            ShiftDriverView(model: model, serviceRepository: serviceRepository)
                .onChange(of: scenePhase, initial: true) {
                    if scenePhase == .active { ShiftReminderCenter.shared.didBecomeActive() }
                }
        }
    }
}

private enum ReminderIDs {
    static let category = "vehicle.shiftReminder"
    static let snooze = "vehicle.shiftReminder.snooze"
    static let cancel = "vehicle.shiftReminder.cancel"

    #if DEBUG
    static let scope = "dev"
    static let otherScope = "release"
    static let unit: ShiftReminderPlan.Unit = .minutes
    #else
    static let scope = "release"
    static let otherScope = "dev"
    static let unit: ShiftReminderPlan.Unit = .hours
    #endif

    static var request: String { "vehicle.shiftReminder.\(scope)" }
    static var otherRequest: String { "vehicle.shiftReminder.\(otherScope)" }
}

@MainActor
final class ShiftReminderDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        ShiftReminderCenter.shared.register(delegate: self)
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        let options: UNNotificationPresentationOptions =
            notification.request.content.categoryIdentifier == ReminderIDs.category ? [.banner, .list, .sound] : []
        Task { @MainActor in completionHandler(options) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let notification = response.notification.request
        let shiftID = notification.content.userInfo["shift"] as? String
        let dueUnix = notification.content.userInfo["due"] as? Double
        let action = response.actionIdentifier
        let isReminder = notification.identifier == ReminderIDs.request
            && notification.content.categoryIdentifier == ReminderIDs.category

        // The async Objective-C bridge can invoke the system's completion off the main thread.
        Task { @MainActor in
            defer { completionHandler() }
            guard isReminder, let shiftID, let dueUnix else { return }
            await ShiftReminderCenter.shared.respond(action: action, shiftID: shiftID, dueUnix: dueUnix)
        }
    }
}

@MainActor
@Observable
final class ShiftReminderCenter {
    static let shared = ShiftReminderCenter()

    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private static let key = "shiftReminder.\(ReminderIDs.scope)."
    private var plan: ShiftReminderPlan?
    private var active = false
    private var revision = 0
    @ObservationIgnored private var pendingWork: Task<Void, Never>?

    private(set) var enabled = false
    private(set) var delay = 8
    private(set) var snoozeMinutes = 15
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var requesting = false
    private(set) var deliveryError = false

    private init() {
        let key = Self.key
        enabled = defaults.bool(forKey: key + "enabled")
        delay = min(24, max(1, (defaults.object(forKey: key + "delay") as? Int) ?? 8))
        snoozeMinutes = min(60, max(1, (defaults.object(forKey: key + "snooze") as? Int) ?? 15))
        active = defaults.bool(forKey: key + "active")
        if let data = defaults.data(forKey: key + "plan") {
            plan = try? JSONDecoder().decode(ShiftReminderPlan.self, from: data)
        }
    }

    func register(delegate: UNUserNotificationCenterDelegate) {
        center.delegate = delegate
        center.removePendingNotificationRequests(withIdentifiers: [ReminderIDs.otherRequest])
        center.removeDeliveredNotifications(withIdentifiers: [ReminderIDs.otherRequest])
        let snooze = UNNotificationAction(identifier: ReminderIDs.snooze, title: "דחה", options: [])
        let cancel = UNNotificationAction(identifier: ReminderIDs.cancel, title: "בטל תזכורת", options: [.destructive])
        let category = UNNotificationCategory(identifier: ReminderIDs.category,
                                              actions: [snooze, cancel], intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    func setEnabled(_ requested: Bool) async {
        guard !requesting else { return }
        deliveryError = false
        enabled = requested
        defaults.set(requested, forKey: Self.key + "enabled")
        if requested {
            requesting = true
            defer { requesting = false }
            authorization = await center.notificationSettings().authorizationStatus
            if authorization == .notDetermined {
                do { _ = try await center.requestAuthorization(options: [.alert, .sound]) }
                catch { deliveryError = true }
                authorization = await center.notificationSettings().authorizationStatus
            }
        } else {
            plan?.scheduledFor = nil
            persistPlan()
            clearNotifications()
        }
        await enqueue().value
    }

    func setDelay(_ value: Int) {
        delay = min(24, max(1, value))
        defaults.set(delay, forKey: Self.key + "delay")
        enqueue()
    }

    func setSnoozeMinutes(_ value: Int) {
        snoozeMinutes = min(60, max(1, value))
        defaults.set(snoozeMinutes, forKey: Self.key + "snooze")
    }

    func track(shiftID: String, openedAt: Date?) {
        let wasActive = active
        let previous = plan
        if plan?.shiftID != shiftID {
            clearNotifications()
            plan = ShiftReminderPlan(shiftID: shiftID, openedAt: openedAt ?? .now)
        } else if let openedAt {
            plan?.openedAt = openedAt
        }
        active = true
        guard !wasActive || previous != plan else { return }
        persistPlan()
        enqueue()
    }

    func untrack(keepPlan: Bool) {
        guard active || (!keepPlan && plan != nil) else { return }
        active = false
        if keepPlan { plan?.scheduledFor = nil } else { plan = nil }
        persistPlan()
        clearNotifications()
        enqueue()
    }

    func didBecomeActive() { enqueue() }

    func respond(action: String, shiftID: String, dueUnix: TimeInterval) async {
        guard action == ReminderIDs.snooze || action == ReminderIDs.cancel,
              enabled, active, var record = plan,
              record.matches(shiftID: shiftID, dueUnix: dueUnix) else { return }
        if action == ReminderIDs.snooze {
            record.snooze(from: .now, minutes: snoozeMinutes)
        } else {
            record.cancel()
        }
        plan = record
        persistPlan()
        clearNotifications()
        await enqueue().value
    }

    private func persistPlan() {
        defaults.set(active, forKey: Self.key + "active")
        if let plan, let data = try? JSONEncoder().encode(plan) {
            defaults.set(data, forKey: Self.key + "plan")
        } else {
            defaults.removeObject(forKey: Self.key + "plan")
        }
    }

    private func clearNotifications() {
        center.removePendingNotificationRequests(withIdentifiers: [ReminderIDs.request])
        center.removeDeliveredNotifications(withIdentifiers: [ReminderIDs.request])
    }

    @discardableResult
    private func enqueue() -> Task<Void, Never> {
        revision += 1
        let ticket = revision
        let previous = pendingWork
        let task = Task { [weak self] in
            await previous?.value
            guard let self, ticket == self.revision else { return }
            await self.reconcile(ticket: ticket)
            if ticket == self.revision { self.pendingWork = nil }
        }
        pendingWork = task
        return task
    }

    private func reconcile(ticket: Int) async {
        let status = await center.notificationSettings().authorizationStatus
        guard ticket == revision else { return }
        authorization = status
        let authorized = [.authorized, .provisional, .ephemeral].contains(status)
        guard enabled, active, authorized, let record = plan,
              let due = record.due(at: delay, in: ReminderIDs.unit) else {
            clearNotifications()
            if plan?.scheduledFor != nil {
                plan?.scheduledFor = nil
                persistPlan()
            }
            return
        }
        // Treat any successfully scheduled past notification as delivered to avoid a repeat on app launch.
        if record.scheduledFor == due {
            if due <= .now { return }
            let inQueue = await center.pendingNotificationRequests().contains { $0.identifier == ReminderIDs.request }
            guard ticket == revision, !inQueue else { return }
        }
        clearNotifications()
        let content = UNMutableNotificationContent()
        content.title = "המשמרת עדיין פתוחה"
        content.body = "אפשר לסגור את המשמרת באפליקציה או לדחות את התזכורת."
        content.sound = .default
        content.categoryIdentifier = ReminderIDs.category
        content.userInfo = ["shift": record.shiftID, "due": due.timeIntervalSince1970]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, due.timeIntervalSinceNow), repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: ReminderIDs.request, content: content, trigger: trigger))
            guard ticket == revision else {
                // A newer queued operation owns the next submission, so clearing here is safe.
                clearNotifications()
                return
            }
            plan?.scheduledFor = due
            persistPlan()
            deliveryError = false
        } catch {
            if ticket == revision { deliveryError = true }
        }
    }
}
