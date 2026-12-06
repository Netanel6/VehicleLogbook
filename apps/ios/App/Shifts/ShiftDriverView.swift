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

    @State private var editingShift = false
    @FocusState private var focusedField: Field?
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Field: Hashable { case email, password, displayName, plate, odometer, note }

    var body: some View {
        NavigationStack {
            VehiclePage {
                switch model.state {
                case .connecting:
                    VehicleCard { ProgressView("בודק התחברות…") }
                case .unavailable:
                    ContentUnavailableView("החיבור לא הוגדר", systemImage: "network.slash",
                                           description: Text("יש להגדיר את סביבת Firebase לפני הכניסה."))
                case .signedOut:
                    identityHero
                    signInSection
                case .needsDisplayName:
                    identityHero
                    displayNameOnboarding
                    sessionActions
                case .ready:
                    VehicleHero(icon: "car.side.fill") {
                        greeting
                        Text("ניהול משמרות ואירועי רכב").font(.subheadline)
                    }
                    shiftDashboard
                    shortcuts
                    sessionActions
                case .blocked:
                    ContentUnavailableView("לא ניתן לטעון משמרת", systemImage: "exclamationmark.triangle",
                                           description: Text("בדוק את החיבור או את הרשאת הנהג ורענן."))
                    feedbackSection
                    sessionActions
                }
            }
            .disabled(model.busy)
            .vehicleKeyboard(isEditing: focusedField != nil) { focusedField = nil }
            .navigationTitle("ספר רכב")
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
            focusedField = nil
            if state != .needsDisplayName { displayNameDraft = "" }
            syncReminder()
        }
        .onChange(of: model.active?.id) { _, _ in syncReminder() }
        .onChange(of: model.active?.openedAt) { _, _ in syncReminder() }
    }

    private var identityHero: some View {
        VehicleHero(icon: "car.side.fill") {
            Text("ספר רכב").font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text("ניהול משמרות ואירועי רכב").font(.subheadline)
        }
    }

    private var displayNameOnboarding: some View {
        VehicleCard {
            VehicleHeading(title: "איך קוראים לך?")
            Text("השם יוצג למנהל ליד המשמרות שלך. צריך להגדיר אותו רק פעם אחת.")
                .font(.subheadline).foregroundStyle(.secondary)
            VehicleField(title: "שם להצגה") {
                TextField("שם להצגה", text: $displayNameDraft)
                    .textContentType(.name)
                    .focused($focusedField, equals: .displayName)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("driver-display-name")
            }
            VehiclePrimaryButton(title: "שמירה והמשך", icon: "checkmark") {
                focusedField = nil
                Task { await model.saveDisplayName(displayNameDraft) }
            }
            .disabled(DriverDisplayName.normalized(displayNameDraft) == nil)
            .accessibilityIdentifier("driver-save-display-name")
            if model.busy { ProgressView("שומר את השם…") }
            if let notice = model.notice { VehicleNoticeRow(notice: notice) }
        }
    }

    private var greeting: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Text(model.displayName.map { "\(salutation(at: context.date)), \($0)" } ?? "יומן הנהג")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("driver-greeting")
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
        VehicleCard {
            VehicleHeading(title: "כניסה לחשבון הנהג")
            #if DEBUG
            Text(FirebaseShiftDriver.usesEmulator ? "אמולטור מקומי" : "Firebase Dev")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("driver-sign-in-environment")
            #endif
            VehicleField(title: "כתובת אימייל") {
                TextField("כתובת אימייל", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .focused($focusedField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
            }
            VehicleField(title: "סיסמה") {
                SecureField("סיסמה", text: $password)
                    .textContentType(.password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
            }
            VehiclePrimaryButton(title: "כניסת נהג", icon: "person.crop.circle.badge.checkmark") {
                focusedField = nil
                let candidate = password
                password = ""
                Task { await model.signIn(email: email, password: candidate) }
            }
            .disabled(email.isEmpty || password.isEmpty)
            if model.busy { ProgressView("מתחבר…") }
            if let notice = model.notice { VehicleNoticeRow(notice: notice) }
        }
    }

    private var shiftDashboard: some View {
        VehicleCard {
            if let shift = model.active {
                NavigationLink {
                    shiftHistoryScreen
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("משמרת פעילה", systemImage: "circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.green, .primary)
                                .accessibilityIdentifier("driver-active-shift")
                            Spacer()
                            Image(systemName: "chevron.forward").foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        Text(shift.plate).font(.largeTitle.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                            .accessibilityLabel("לוחית רישוי \(shift.plate)")
                        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
                        layout {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("שעת פתיחה").font(.caption).foregroundStyle(.secondary)
                                Text(shift.openedAt.map { VehicleTheme.date($0, date: .omitted, time: .shortened) } ?? "לא זמינה")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    .accessibilityIdentifier("driver-shift-opened-at")
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ק״מ בפתיחה").font(.caption).foregroundStyle(.secondary)
                                Text(shift.startKm.formatted()).font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("פותח את היסטוריית המשמרות")
                .accessibilityIdentifier("driver-active-history")
            } else {
                VehicleHeading(title: "אין משמרת פעילה")
                    .accessibilityIdentifier("driver-no-active-shift")
                Text("הזן רכב ומד אוץ כדי להתחיל משמרת.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if editingShift {
                shiftForm
            } else {
                VehiclePrimaryButton(title: model.active == nil ? "פתיחת משמרת" : "סיום משמרת",
                                     icon: model.active == nil ? "play.fill" : "stop.fill",
                                     outlined: model.active != nil) { editingShift = true }
                    .accessibilityIdentifier("driver-show-shift-form")
                    .disabled(model.shiftNeedsRefresh)
            }
            if model.busy { ProgressView("מתקשר עם השרת…") }
            if let notice = model.notice {
                VehicleNoticeRow(notice: notice).accessibilityIdentifier("shift-message")
            } else if model.profileUnavailable {
                Text("שם הנהג לא נטען. אפשר להמשיך לעבוד או לרענן.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var shortcuts: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            if let serviceRepository {
                NavigationLink {
                    ServiceEventsView(repository: serviceRepository)
                } label: {
                    VehicleShortcut(title: "אירועי שירות", icon: "wrench.and.screwdriver")
                }
                .accessibilityIdentifier("driver-service-events")
            }
            NavigationLink {
                shiftHistoryScreen
            } label: {
                VehicleShortcut(title: "היסטוריית משמרות", icon: "clock.arrow.circlepath")
            }
            .accessibilityIdentifier(model.active == nil ? "driver-idle-history" : "driver-history-shortcut")
        }
        .buttonStyle(.plain)
    }

    private var shiftHistoryScreen: some View {
        DriverShiftHistoryView(load: model.loadShiftHistory)
    }

    private var shiftForm: some View {
        let closing = model.active != nil
        return VStack(alignment: .leading, spacing: 12) {
            if !closing {
                VehicleField(title: "מספר לוחית רישוי") {
                    TextField("מספר לוחית רישוי", text: $plate)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .plate)
                }
            }
            let kmTitle = closing ? "ק״מ בסיום" : "ק״מ בפתיחה"
            VehicleField(title: kmTitle) {
                TextField(kmTitle, text: $km)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .odometer)
            }
            if let shift = model.active,
               let distance = VehicleShiftDistance.kilometers(start: shift.startKm, end: Int(km)) {
                Label("מרחק לפי מד האוץ: \(distance.formatted()) ק״מ", systemImage: "road.lanes")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("driver-shift-distance-preview")
            }
            VehicleField(title: "הערה (לא חובה)") {
                TextField("הערה (לא חובה)", text: $note, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focusedField, equals: .note)
            }
            VehiclePrimaryButton(title: closing ? "סגירת משמרת" : "פתיחת משמרת",
                                 icon: closing ? "stop.fill" : "play.fill") {
                focusedField = nil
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
            Button("סגירת הטופס") {
                focusedField = nil
                editingShift = false
            }
            .font(.subheadline)
        }
    }

    @ViewBuilder
    private var feedbackSection: some View {
        if model.busy || model.notice != nil {
            VehicleCard {
                if model.busy { ProgressView("מתקשר עם השרת…") }
                if let notice = model.notice { VehicleNoticeRow(notice: notice) }
            }
        }
    }

    private var sessionActions: some View {
        VehicleCard {
            if model.state == .ready {
                NavigationLink {
                    ShiftReminderSettingsView(reminders: reminders)
                } label: {
                    Label("שעות עבודה", systemImage: "bell")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("driver-work-hours")
                Divider()
            }
            Button {
                Task { await model.signOut(); if model.state == .signedOut { resetForm() } }
            } label: {
                Label("התנתקות", systemImage: "rectangle.portrait.and.arrow.forward")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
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
        focusedField = nil
        editingShift = false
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

    private enum Period: String, CaseIterable, Identifiable {
        case all = "כל התקופות"
        case month = "החודש"
        case week = "השבוע"
        var id: Self { self }

        func includes(_ date: Date, now: Date) -> Bool {
            guard self != .all else { return true }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem") ?? .current
            calendar.firstWeekday = 1
            let component: Calendar.Component = self == .month ? .month : .weekOfYear
            guard let interval = calendar.dateInterval(of: component, for: now) else { return false }
            return date >= interval.start && date < interval.end
        }
    }

    @State private var period: Period = .all
    @Environment(\.dynamicTypeSize) private var typeSize
    private var visibleRows: [DriverShiftHistoryEntry] {
        let now = Date.now
        return rows.filter { period.includes($0.openedAt, now: now) }
    }

    var body: some View {
        VehiclePage {
            VehicleHero(icon: "clock.arrow.circlepath") {
                Text("היסטוריית משמרות").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("שעות, רכבים ומרחקים").font(.subheadline)
            }
            switch phase {
            case .loading:
                VehicleCard { ProgressView("טוען את המשמרות מהשרת…") }
            case .ready:
                if !rows.isEmpty {
                    Menu {
                        Picker("תקופה", selection: $period) {
                            ForEach(Period.allCases) { item in Text(item.rawValue).tag(item) }
                        }
                    } label: {
                        Label(period.rawValue, systemImage: "line.3.horizontal.decrease")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(VehicleTheme.blue.opacity(0.10), in: Capsule())
                    }
                    .accessibilityIdentifier("driver-shift-history-period")
                }
                if visibleRows.isEmpty {
                    ContentUnavailableView("אין משמרות להצגה", systemImage: "clock.arrow.circlepath",
                                           description: Text(rows.isEmpty
                                                ? "המשמרות שלך יופיעו כאן אחרי הפתיחה הראשונה."
                                                : "לא נמצאו משמרות בתקופה הזו. אפשר לבחור תקופה אחרת."))
                }
                ForEach(visibleRows) { row in historyCard(row) }
            case .failed:
                VehicleCard {
                    VehicleNoticeRow(notice: .init(message: "לא ניתן לטעון את המשמרות. בדוק את החיבור ונסה שוב.",
                                                   style: .error))
                }
            }
        }
        .navigationTitle("היסטוריית המשמרות שלי")
        .toolbar {
            if phase == .failed && !loading {
                ToolbarItem(placement: .topBarTrailing) {
                    VehicleRefreshButton { await refresh() }
                }
            }
            if phase == .ready && !rows.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: ShiftHistoryExport(rows: rows.map {
                        .init(plate: $0.plate, openedAt: $0.openedAt, closedAt: $0.closedAt,
                              startKm: $0.startKm, endKm: $0.endKm)
                    }), preview: SharePreview("היסטוריית המשמרות שלי")) {
                        Label("ייצוא לאקסל", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                    }
                    .accessibilityHint("מייצא את כל המשמרות שנטענו, ללא הסינון")
                    .accessibilityIdentifier("driver-shift-history-export")
                }
            }
        }
        .task { if phase == .loading { await refresh() } }
    }

    private func historyCard(_ row: DriverShiftHistoryEntry) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return VehicleCard {
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    Text(VehicleTheme.date(row.openedAt, date: .numeric, time: .omitted)).font(.headline)
                    Label(row.plate, systemImage: "car").accessibilityLabel("לוחית רישוי \(row.plate)")
                    let start = VehicleTheme.date(row.openedAt, date: .omitted, time: .shortened)
                    if let closedAt = row.closedAt {
                        let end = VehicleTheme.date(closedAt, date: .omitted, time: .shortened)
                        Label("\(start) – \(end)", systemImage: "clock")
                    } else {
                        Label("נפתחה ב־\(start)", systemImage: "clock")
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let distance = VehicleShiftDistance.kilometers(start: row.startKm, end: row.endKm),
                   row.closedAt != nil {
                    Text("\(distance.formatted()) ק״מ").font(.headline.monospacedDigit()).foregroundStyle(.tint)
                } else if row.closedAt == nil {
                    Label("פעילה", systemImage: "circle.fill").font(.caption.weight(.semibold))
                }
            }
            DisclosureGroup("פרטי מד אוץ וזמנים") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("פתיחה: \(VehicleTheme.date(row.openedAt, date: .numeric, time: .shortened)) · \(row.startKm.formatted()) ק״מ")
                    if let closedAt = row.closedAt {
                        Text("סגירה: \(VehicleTheme.date(closedAt, date: .numeric, time: .shortened))")
                    }
                    if let endKm = row.endKm { Text("מד אוץ בסיום: \(endKm.formatted()) ק״מ") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 5)
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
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
    var outlined = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(VehicleActionStyle(outlined: outlined))
    }
}

private struct VehicleActionStyle: ButtonStyle {
    let outlined: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(outlined ? Color.primary : Color.white)
            .background(outlined ? VehicleTheme.surface : VehicleTheme.blue,
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                if outlined { RoundedRectangle(cornerRadius: 13).strokeBorder(VehicleTheme.blue, lineWidth: 1.5) }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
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
                VehicleHero(icon: "bell.badge") {
                    Text("שעות עבודה").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("תזכורת מקומית לסיום משמרת").font(.subheadline)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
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
        .scrollContentBackground(.hidden)
        .background(VehicleTheme.canvas.ignoresSafeArea())
        .tint(VehicleTheme.blue)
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
