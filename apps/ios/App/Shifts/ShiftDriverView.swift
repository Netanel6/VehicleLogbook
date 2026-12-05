import CoreTransferable
import StarterCore
import SwiftUI
import UniformTypeIdentifiers

struct ShiftDriverView: View {
    @State var model: ShiftDriverModel
    let serviceRepository: (any ServiceEventsRepository)?
    @State private var reminders = ShiftReminderCenter.shared
    @State private var email = ""
    @State private var password = ""
    @State private var displayNameDraft = ""
    @State private var plate = ""
    @State private var km = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                switch model.state {
                case .connecting:
                    Section { ProgressView("בודק התחברות…") }
                case .unavailable:
                    ContentUnavailableView("החיבור לא הוגדר", systemImage: "network.slash",
                                           description: Text("יש להגדיר את סביבת Firebase לפני הכניסה."))
                case .signedOut:
                    signInSection
                case .needsDisplayName:
                    displayNameOnboarding
                    sessionActions
                case .ready:
                    if let shift = model.active {
                        activeShiftOverview(shift)
                    }
                    shiftForm
                    if let serviceRepository {
                        Section {
                            NavigationLink {
                                ServiceEventsView(repository: serviceRepository)
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("אירועי שירות").font(.headline)
                                        Text("כניסה למוסך, שטיפה ועוד, גם ללא משמרת")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: "wrench.and.screwdriver").foregroundStyle(Color.accentColor)
                                }
                                .padding(.vertical, 4)
                            }
                            .accessibilityIdentifier("driver-service-events")
                        }
                    }
                    if model.active == nil {
                        idleHistorySection
                    }
                    sessionActions
                case .blocked:
                    ContentUnavailableView("לא ניתן לטעון משמרת", systemImage: "exclamationmark.triangle",
                                           description: Text("בדוק את החיבור או את הרשאת הנהג ורענן."))
                    feedbackSection
                    sessionActions
                }
            }
            .disabled(model.busy)
            .navigationTitle("יומן רכב")
            .toolbar {
                if model.canRetryServer && !model.busy {
                    ToolbarItem(placement: .topBarTrailing) {
                        VehicleRefreshButton {
                            let previous = model.active?.id
                            await model.retryServer()
                            if model.state == .ready && previous != model.active?.id { resetForm() }
                        }
                    }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task { if model.state == .connecting { await model.refresh() } }
        .onChange(of: model.state, initial: true) { _, state in
            if state != .needsDisplayName { displayNameDraft = "" }
            syncReminder()
        }
        .onChange(of: model.active?.id) { _, _ in syncReminder() }
        .onChange(of: model.active?.openedAt) { _, _ in syncReminder() }
    }

    private var displayNameOnboarding: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("איך קוראים לך?", systemImage: "person.crop.circle")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("השם יוצג למנהל ליד המשמרות שלך. צריך להגדיר אותו רק פעם אחת.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            TextField("שם להצגה", text: $displayNameDraft)
                .textContentType(.name)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .accessibilityIdentifier("driver-display-name")
            VehiclePrimaryButton(title: "שמירה והמשך", icon: "checkmark") {
                Task { await model.saveDisplayName(displayNameDraft) }
            }
            .disabled(DriverDisplayName.normalized(displayNameDraft) == nil)
            .accessibilityIdentifier("driver-save-display-name")
        } footer: {
            if model.busy { ProgressView("שומר את השם…") }
            if let notice = model.notice { VehicleNoticeRow(notice: notice) }
        }
    }

    @ViewBuilder
    private var greeting: some View {
        if let name = model.displayName {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text("\(salutation(at: context.date)), \(name)")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("driver-greeting")
            }
        }
    }

    private func salutation(at date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem") ?? .current
        switch calendar.component(.hour, from: date) {
        case 5..<12: return "בוקר טוב"
        case 12..<18: return "צהריים טובים"
        default: return "ערב טוב"
        }
    }

    private var signInSection: some View {
        Section {
            TextField("כתובת אימייל", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
            SecureField("סיסמה", text: $password).textContentType(.password)
            VehiclePrimaryButton(title: "כניסת נהג", icon: "person.crop.circle.badge.checkmark") {
                let candidate = password
                password = ""
                Task { await model.signIn(email: email, password: candidate) }
            }
            .disabled(email.isEmpty || password.isEmpty)
        } header: {
            Text("כניסה לחשבון הנהג")
            #if DEBUG
            Text(FirebaseShiftDriver.usesEmulator ? "אמולטור מקומי" : "Firebase Dev")
                .font(.caption)
                .accessibilityIdentifier("driver-sign-in-environment")
            #endif
        } footer: {
            if model.busy { ProgressView("מתחבר…") }
            if let notice = model.notice { VehicleNoticeRow(notice: notice) }
        }
    }

    private func activeShiftOverview(_ shift: ActiveShift) -> some View {
        Section {
            greeting
            NavigationLink {
                shiftHistoryScreen
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Label {
                        Text("משמרת פעילה")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    .font(.headline)
                    .accessibilityIdentifier("driver-active-shift")
                    Text(shift.plate).font(.largeTitle.weight(.semibold).monospacedDigit())
                        .accessibilityLabel("לוחית רישוי \(shift.plate)")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ק״מ בפתיחה: \(shift.startKm.formatted())")
                        if let openedAt = shift.openedAt {
                            Text("נפתחה: \(openedAt.formatted(.dateTime.day().month().hour().minute()))")
                                .accessibilityIdentifier("driver-shift-opened-at")
                        } else {
                            Text("שעת הפתיחה עדיין לא זמינה")
                        }
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    Text("להיסטוריית המשמרות")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }
            .accessibilityIdentifier("driver-active-history")
        }
    }

    private var idleHistorySection: some View {
        Section {
            NavigationLink {
                shiftHistoryScreen
            } label: {
                Label("היסטוריית משמרות", systemImage: "clock.arrow.circlepath")
                    .font(.subheadline)
            }
            .accessibilityIdentifier("driver-idle-history")
        }
    }

    private var shiftHistoryScreen: some View {
        DriverShiftHistoryView(load: model.loadShiftHistory)
    }

    private var shiftForm: some View {
        Section {
            if model.active == nil {
                greeting
                TextField("מספר לוחית רישוי", text: $plate).keyboardType(.numberPad)
            }
            TextField(model.active == nil ? "ק״מ בפתיחה" : "ק״מ בסיום", text: $km)
                .keyboardType(.numberPad)
            if let shift = model.active,
               let distance = VehicleShiftDistance.kilometers(start: shift.startKm, end: Int(km)) {
                Label("מרחק לפי מד האוץ: \(distance.formatted()) ק״מ", systemImage: "road.lanes")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("driver-shift-distance-preview")
            }
            TextField("הערה (לא חובה)", text: $note, axis: .vertical)
                .lineLimit(1...4)
            let closing = model.active != nil
            VehiclePrimaryButton(title: closing ? "סגירת משמרת" : "פתיחת משמרת",
                                 icon: closing ? "stop.fill" : "play.fill") {
                Task {
                    if closing {
                        await model.end(odometer: km, note: note)
                        if model.active == nil { resetForm() }
                    } else {
                        await model.start(plate: plate, odometer: km, note: note)
                        if model.active != nil { resetForm() }
                    }
                }
            }
            .accessibilityIdentifier("driver-main-action")
            .disabled(model.shiftNeedsRefresh)
        } header: {
            if model.active == nil {
                Text("משמרת חדשה")
                    .accessibilityIdentifier("driver-no-active-shift")
            } else {
                Text("פרטי סגירת משמרת")
            }
        } footer: {
            if model.busy { ProgressView("מתקשר עם השרת…") }
            if let notice = model.notice {
                VehicleNoticeRow(notice: notice).accessibilityIdentifier("shift-message")
            } else if model.profileUnavailable {
                Text("שם הנהג לא נטען. אפשר להמשיך לעבוד או לרענן.")
            }
        }
    }

    @ViewBuilder
    private var feedbackSection: some View {
        if model.busy || model.notice != nil {
            Section {
                if model.busy { ProgressView("מתקשר עם השרת…") }
                if let notice = model.notice { VehicleNoticeRow(notice: notice) }
            }
        }
    }

    private var sessionActions: some View {
        Section {
            if model.state == .ready {
                NavigationLink {
                    ShiftReminderSettingsView(reminders: reminders)
                } label: {
                    Label("שעות עבודה", systemImage: "bell")
                }
                .accessibilityIdentifier("driver-work-hours")
            }
            Button {
                Task { await model.signOut(); if model.state == .signedOut { resetForm() } }
            } label: {
                Label("התנתקות", systemImage: "rectangle.portrait.and.arrow.forward")
            }
        }
    }

    private func syncReminder() {
        switch model.state {
        case .ready, .needsDisplayName:
            if let shift = model.active {
                reminders.track(shiftID: shift.id, openedAt: shift.openedAt)
            } else {
                reminders.untrack(keepPlan: false)
            }
        case .signedOut:
            reminders.untrack(keepPlan: true)
        case .connecting, .blocked, .unavailable:
            // An unconfirmed read must not cancel an existing reminder.
            break
        }
    }

    private func resetForm() {
        plate = ""
        km = ""
        note = ""
    }
}

private struct DriverShiftHistoryView: View {
    let load: @MainActor () async throws -> [DriverShiftHistoryEntry]
    @State private var phase: Phase = .loading
    @State private var rows: [DriverShiftHistoryEntry] = []
    @State private var loading = false

    private enum Phase { case loading, ready, failed }

    var body: some View {
        List {
            switch phase {
            case .loading:
                ProgressView("טוען את המשמרות מהשרת…")
            case .ready:
                if rows.isEmpty {
                    ContentUnavailableView("אין משמרות להצגה", systemImage: "clock.arrow.circlepath",
                                           description: Text("המשמרות שלך יופיעו כאן אחרי הפתיחה הראשונה."))
                } else {
                    ShareLink(item: ShiftHistoryExport(rows: rows.map {
                        .init(plate: $0.plate, openedAt: $0.openedAt, closedAt: $0.closedAt,
                              startKm: $0.startKm, endKm: $0.endKm)
                    }), preview: SharePreview("היסטוריית המשמרות שלי")) {
                        Label("ייצוא לאקסל", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("driver-shift-history-export")
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("רכב \(row.plate)").font(.headline)
                            Text(row.closedAt == nil ? "משמרת פעילה" : "משמרת סגורה")
                                .font(.subheadline.weight(.medium))
                            Text("פתיחה: \(row.openedAt.formatted(.dateTime.day().month().year().hour().minute())) · \(row.startKm.formatted()) ק״מ")
                            if let closedAt = row.closedAt, let endKm = row.endKm {
                                Text("סגירה: \(closedAt.formatted(.dateTime.day().month().year().hour().minute())) · \(endKm.formatted()) ק״מ")
                                if let distance = VehicleShiftDistance.kilometers(start: row.startKm, end: endKm) {
                                    Text("מרחק במשמרת: \(distance.formatted()) ק״מ")
                                        .fontWeight(.semibold)
                                }
                            }
                        }
                        .font(.subheadline)
                        .padding(.vertical, 4)
                    }
                }
            case .failed:
                VehicleNoticeRow(notice: .init(message: "לא ניתן לטעון את המשמרות. בדוק את החיבור ונסה שוב.",
                                               style: .error))
            }
        }
        .navigationTitle("היסטוריית המשמרות שלי")
        .toolbar {
            if phase == .failed && !loading {
                ToolbarItem(placement: .topBarTrailing) {
                    VehicleRefreshButton { await refresh() }
                }
            }
        }
        .task { if phase == .loading { await refresh() } }
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        phase = .loading
        defer { loading = false }
        do {
            let updated = try await load()
            try Task.checkCancellation()
            rows = updated
            phase = .ready
        } catch is CancellationError {
            // A dismissed screen or stale auth session must not display a result.
        } catch {
            guard !Task.isCancelled else { return }
            rows = []
            phase = .failed
        }
    }
}

private struct ShiftHistoryExport: Transferable, Sendable {
    let rows: [VehicleHistoryWorkbook.Shift]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "xlsx") ?? .spreadsheet) { export in
            try Task.checkCancellation()
            let data = try VehicleHistoryWorkbook.make(export.rows)
            try Task.checkCancellation()
            let url = try VehicleHistoryWorkbook.stageForSharing(data, report: .shifts)
            return SentTransferredFile(url, allowAccessingOriginalFile: false)
        }
    }
}

struct VehicleRefreshButton: View {
    let action: @MainActor () async -> Void

    var body: some View {
        Button { Task { await action() } } label: {
            Label("רענון", systemImage: "arrow.clockwise")
                .labelStyle(.titleAndIcon)
        }
        .accessibilityIdentifier("vehicle-refresh")
    }
}

struct VehiclePrimaryButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

struct VehicleNoticeRow: View {
    let notice: VehicleNotice

    private var appearance: (String, Color) {
        switch notice.style {
        case .success: ("checkmark.circle.fill", .green)
        case .warning: ("info.circle", .secondary)
        case .error: ("exclamationmark.circle.fill", .red)
        }
    }

    var body: some View {
        Label {
            Text(notice.message).foregroundStyle(.primary)
        } icon: {
            Image(systemName: appearance.0).foregroundStyle(appearance.1)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private struct ShiftReminderSettingsView: View {
    let reminders: ShiftReminderCenter
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Toggle("תזכורת למשמרת פתוחה", isOn: Binding(
                    get: { reminders.enabled },
                    set: { enabled in Task { await reminders.setEnabled(enabled) } }
                ))
                .disabled(reminders.requesting)
                Stepper(value: Binding(get: { reminders.delay }, set: reminders.setDelay), in: 1...24) {
                    LabeledContent("תזכורת אחרי", value: delayLabel)
                }
                .disabled(!reminders.enabled)
                Stepper(value: Binding(get: { reminders.snoozeMinutes }, set: reminders.setSnoozeMinutes), in: 1...60) {
                    LabeledContent("משך דחייה", value: "\(reminders.snoozeMinutes) דק׳")
                }
                .disabled(!reminders.enabled)
                if reminders.enabled, reminders.authorization == .denied {
                    Label("ההתראות כבויות ליישום בהגדרות iOS.", systemImage: "bell.slash")
                        .font(.subheadline)
                    Button("פתח הגדרות iOS") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                if reminders.deliveryError {
                    Label("לא ניתן לתזמן את ההתראה כרגע.", systemImage: "exclamationmark.circle")
                        .font(.subheadline)
                }
            } header: {
                Text("תזכורת לסיום משמרת")
            } footer: {
                Text("הזמן נספר מפתיחת המשמרת. התזכורת מקומית למכשיר, ודחייה או ביטול לא סוגרים את המשמרת.")
            }
            #if DEBUG
            Section {
                Label("בגרסת הפיתוח הזמן נמדד בדקות כדי שאפשר יהיה לבדוק מהר.", systemImage: "clock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            #endif
        }
        .navigationTitle("שעות עבודה")
        .navigationBarTitleDisplayMode(.inline)
        .task { reminders.didBecomeActive() }
    }

    private var delayLabel: String {
        #if DEBUG
        return reminders.delay == 1 ? "דקה אחת" : "\(reminders.delay) דקות"
        #else
        return reminders.delay == 1 ? "שעה אחת" : "\(reminders.delay) שעות"
        #endif
    }
}
