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
    @State private var selectedTab: DriverTab = .home
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedField: Field?
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Field: Hashable { case email, password, displayName, plate, odometer, note }

    private enum DriverTab: Hashable { case home, service, history, settings }

    var body: some View {
        Group {
            if model.state == .ready {
                driverTabs
            } else {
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
                            signOutAction
                        case .blocked:
                            ContentUnavailableView("לא ניתן לטעון משמרת", systemImage: "exclamationmark.triangle",
                                                   description: Text("בדוק את החיבור או את הרשאת הנהג ורענן."))
                            feedbackSection
                            signOutAction
                        case .ready:
                            EmptyView()
                        }
                    }
                    .disabled(model.busy)
                    .vehicleKeyboard(isEditing: focusedField != nil) { focusedField = nil }
                    .navigationTitle("ספר רכב")
                    .toolbar { refreshAction }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task { if model.state == .connecting { await model.refresh() } }
        .onChange(of: model.state, initial: true) { _, state in
            focusedField = nil
            if state != .needsDisplayName { displayNameDraft = "" }
            if state == .signedOut { selectedTab = .home; resetForm() }
            syncReminder()
        }
        .onChange(of: model.active?.id) { _, _ in syncReminder() }
        .onChange(of: model.active?.openedAt) { _, _ in syncReminder() }
    }

    private var driverTabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { homeScreen }
                .tabItem { Label("בית", systemImage: "house") }
                .tag(DriverTab.home)
            if let serviceRepository {
                NavigationStack { ServiceEventsView(repository: serviceRepository) }
                    .tabItem { Label("שירות", systemImage: "wrench.and.screwdriver") }
                    .tag(DriverTab.service)
            }
            NavigationStack { shiftHistoryScreen }
                .tabItem { Label("היסטוריה", systemImage: "clock.arrow.circlepath") }
                .tag(DriverTab.history)
            NavigationStack { settingsScreen }
                .tabItem { Label("הגדרות", systemImage: "gearshape") }
                .tag(DriverTab.settings)
        }
        .tint(VehicleTheme.blue)
        .disabled(model.busy)
    }

    private var homeScreen: some View {
        VehiclePage {
            shiftDashboard
            shortcuts
            feedbackSection
            if model.profileUnavailable {
                Text("שם הנהג לא נטען. אפשר להמשיך לעבוד או לרענן.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("ספר רכב")
        .toolbar {
            refreshAction
            ToolbarItem(placement: .topBarLeading) {
                Button { selectedTab = .settings } label: {
                    Label("פרופיל והגדרות", systemImage: "person.crop.circle")
                        .labelStyle(.iconOnly)
                }
            }
        }
        .sheet(isPresented: $editingShift, onDismiss: resetForm) {
            NavigationStack {
                VehiclePage {
                    VehicleCard { shiftForm }
                    feedbackSection
                }
                .navigationTitle(model.active == nil ? "פתיחת משמרת" : "סיום משמרת")
                .vehicleKeyboard(isEditing: focusedField != nil) { focusedField = nil }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("ביטול") { resetForm() }.disabled(model.busy)
                    }
                    refreshAction
                }
            }
            .interactiveDismissDisabled(model.busy)
        }
    }

    @ToolbarContentBuilder
    private var refreshAction: some ToolbarContent {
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
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    greeting
                    Label(model.active == nil ? "מוכן למשמרת" : "משמרת פעילה",
                          systemImage: model.active == nil ? "circle" : "circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(model.active == nil ? Color.white : Color(red: 0.52, green: 0.96, blue: 0.74))
                        .accessibilityIdentifier(model.active == nil ? "driver-no-active-shift" : "driver-active-shift")
                }
                Spacer(minLength: 8)
                Image(systemName: "car.side")
                    .font(.title2.weight(.semibold))
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityHidden(true)
            }
            if let shift = model.active {
                Button { selectedTab = .history } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(shift.plate).font(.largeTitle.bold().monospacedDigit())
                                .environment(\.layoutDirection, .leftToRight)
                                .accessibilityLabel("לוחית רישוי \(shift.plate)")
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.forward").accessibilityHidden(true)
                        }
                        let layout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: 13))
                        layout {
                            if let openedAt = shift.openedAt {
                                shiftMetric("שעת פתיחה", VehicleTheme.date(openedAt, date: .omitted, time: .shortened))
                                    .accessibilityIdentifier("driver-shift-opened-at")
                                TimelineView(.periodic(from: .now, by: 60)) { context in
                                    shiftMetric("זמן במשמרת", VehicleShiftSummary.elapsedLabel(from: openedAt, to: context.date))
                                        .accessibilityIdentifier("driver-shift-elapsed")
                                }
                            }
                            shiftMetric("ק״מ בפתיחה", shift.startKm.formatted())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(13)
                    .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 16))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("פותח את היסטוריית המשמרות")
                .accessibilityIdentifier("driver-active-history")
            } else {
                Text("התחל משמרת באמצעות מספר רכב ומד אוץ.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.86))
            }

            VehiclePrimaryButton(title: model.active == nil ? "פתיחת משמרת" : "סיום משמרת",
                                 icon: model.active == nil ? "play.fill" : "stop.fill") {
                focusedField = nil
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { editingShift = true }
            }
            .accessibilityIdentifier("driver-show-shift-form")
            .disabled(model.shiftNeedsRefresh)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background { VehicleHeroBackdrop() }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private func shiftMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.white.opacity(0.84))
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shortcuts: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return VStack(alignment: .leading, spacing: 10) {
            VehicleHeading(title: "פעולות מהירות")
            layout {
                if serviceRepository != nil {
                    Button { selectedTab = .service } label: {
                        VehicleShortcut(title: "אירועי שירות", icon: "wrench.and.screwdriver",
                                        subtitle: "טיפולים ותיעוד הרכב")
                    }
                    .accessibilityIdentifier("driver-service-events")
                }
                Button { selectedTab = .history } label: {
                    VehicleShortcut(title: "היסטוריית משמרות", icon: "clock.arrow.circlepath",
                                    subtitle: "זמנים, נסיעות ומרחקים")
                }
                .accessibilityIdentifier(model.active == nil ? "driver-idle-history" : "driver-history-shortcut")
            }
            .buttonStyle(.plain)
        }
    }

    private var shiftHistoryScreen: some View {
        DriverShiftHistoryView(revision: model.historyRevision, load: model.loadShiftHistory)
    }

    private var shiftForm: some View {
        let closing = model.active != nil
        return VStack(alignment: .leading, spacing: 12) {
            if !closing {
                VehicleField(title: "מספר לוחית רישוי") {
                    TextField("מספר לוחית רישוי", text: $plate)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .plate)
                        .environment(\.layoutDirection, .leftToRight)
                        .accessibilityIdentifier("driver-shift-plate")
                }
            }
            let kmTitle = closing ? "ק״מ בסיום" : "ק״מ בפתיחה"
            VehicleField(title: kmTitle) {
                TextField(kmTitle, text: $km)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .odometer)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityIdentifier("driver-shift-odometer")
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
            .disabled(model.shiftNeedsRefresh || model.busy)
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

    private var settingsScreen: some View {
        VehiclePage {
            VehicleHero(icon: "gearshape") {
                Text("הגדרות הנהג").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("חשבון ושעות עבודה").font(.subheadline)
            }
            VehicleCard {
                if let name = model.displayName {
                    Label(name, systemImage: "person.crop.circle").font(.headline)
                }
                NavigationLink {
                    ShiftReminderSettingsView(reminders: reminders)
                } label: {
                    HStack(spacing: 10) {
                        VehicleIcon(name: "bell")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("שעות עבודה").font(.headline).foregroundStyle(.primary)
                            Text(reminders.enabled ? "תזכורת למשמרת פתוחה מופעלת" : "תזכורת למשמרת פתוחה כבויה")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward").foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("driver-work-hours")
            }
            signOutAction
            feedbackSection
        }
        .navigationTitle("הגדרות")
    }

    private var signOutAction: some View {
        VehicleCard {
            Button(role: .destructive) {
                Task { await model.signOut() }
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
    let revision: Int
    let load: @MainActor () async throws -> [DriverShiftHistoryEntry]
    @State private var phase: Phase = .loading
    @State private var rows: [DriverShiftHistoryEntry] = []
    @State private var loadedRevision: Int?
    @State private var loadingRevision: Int?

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
                    historyOverview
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
            if phase == .failed && loadingRevision == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    VehicleRefreshButton { await refresh(revision: revision) }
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
        .task(id: revision) {
            if loadedRevision != revision, phase != .failed || loadedRevision != nil {
                await refresh(revision: revision)
            }
        }
    }

    private var historyOverview: some View {
        let summary = VehicleShiftSummary(visibleRows.map {
            .init(openedAt: $0.openedAt, closedAt: $0.closedAt, startKm: $0.startKm, endKm: $0.endKm)
        })
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return VehicleCard {
            ViewThatFits(in: .horizontal) {
                HStack { VehicleHeading(title: "סיכום תקופה"); periodPicker }
                VStack(alignment: .leading, spacing: 8) { VehicleHeading(title: "סיכום תקופה"); periodPicker }
            }
            if !visibleRows.isEmpty {
                Divider()
                layout {
                    historyMetric("משמרות שנסגרו", summary.completedCount.formatted(), icon: "checkmark.circle")
                    historyMetric("זמן מצטבר", VehicleShiftSummary.durationLabel(minutes: summary.completedMinutes), icon: "clock")
                    historyMetric("מרחק מתועד", "\(summary.completedKilometers.formatted()) ק״מ", icon: "road.lanes")
                }
                if summary.activeCount > 0 || summary.incompleteDistanceCount > 0 {
                    Text("הסיכום לא כולל משמרות פעילות. מרחק מצטבר מחושב רק כששני ערכי מד האוץ תקינים.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("driver-shift-history-summary")
    }

    private var periodPicker: some View {
        Menu {
            Picker("תקופה", selection: $period) {
                ForEach(Period.allCases) { item in Text(item.rawValue).tag(item) }
            }
        } label: {
            Label(period.rawValue, systemImage: "line.3.horizontal.decrease")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(VehicleTheme.blue.opacity(0.10), in: Capsule())
                .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityIdentifier("driver-shift-history-period")
    }

    private func historyMetric(_ label: String, _ value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: icon).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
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
                        if closedAt >= row.openedAt {
                            Label(VehicleShiftSummary.elapsedLabel(from: row.openedAt, to: closedAt),
                                  systemImage: "timer")
                        }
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

    private func refresh(revision requestedRevision: Int) async {
        guard loadingRevision != requestedRevision else { return }
        loadingRevision = requestedRevision
        phase = .loading
        defer { if loadingRevision == requestedRevision { loadingRevision = nil } }
        do {
            let updated = try await load()
            try Task.checkCancellation()
            guard loadingRevision == requestedRevision else { return }
            rows = updated
            loadedRevision = requestedRevision
            phase = .ready
        } catch is CancellationError {
            // A dismissed screen or stale auth session must not display a result.
        } catch {
            guard !Task.isCancelled, loadingRevision == requestedRevision else { return }
            loadedRevision = requestedRevision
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
            Section("תצוגה מקדימה") {
                VehicleCard {
                    HStack(spacing: 10) {
                        VehicleIcon(name: "bell.badge")
                        VStack(alignment: .leading, spacing: 3) {
                            Text("המשמרת עדיין פתוחה").font(.headline)
                            Text("לאחר \(delayLabel) אפשר לדחות את התזכורת או לבטל אותה.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Label("דחה · בטל תזכורת", systemImage: "bell")
                        .font(.caption.weight(.semibold)).foregroundStyle(VehicleTheme.blue)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityElement(children: .combine)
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
