import SwiftUI

struct ShiftDriverView: View {
    @State var model: ShiftDriverModel
    let serviceRepository: (any ServiceEventsRepository)?
    @State private var email = ""
    @State private var password = ""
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
                case .ready:
                    shiftOverview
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
                    shiftForm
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
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task { await model.refresh() }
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
        } footer: {
            if model.busy { ProgressView("מתחבר…") }
            if let notice = model.notice { VehicleNoticeRow(notice: notice) }
        }
    }

    private var shiftOverview: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                if let shift = model.active {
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
                } else {
                    Label("אין משמרת פתוחה", systemImage: "clock")
                        .font(.headline).foregroundStyle(Color.accentColor)
                        .accessibilityIdentifier("driver-no-active-shift")
                    Text("הזן לוחית וקריאת מד אוץ כדי לפתוח משמרת.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
        }
    }

    private var shiftForm: some View {
        Section {
            if model.active == nil {
                TextField("מספר לוחית רישוי", text: $plate).keyboardType(.numberPad)
            }
            TextField(model.active == nil ? "ק״מ בפתיחה" : "ק״מ בסיום", text: $km)
                .keyboardType(.numberPad)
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
        } header: {
            Text(model.active == nil ? "פרטי משמרת חדשה" : "פרטי סגירת משמרת")
        } footer: {
            if model.busy { ProgressView("מתקשר עם השרת…") }
            if let notice = model.notice {
                VehicleNoticeRow(notice: notice).accessibilityIdentifier("shift-message")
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
            Button { Task { await model.refresh() } } label: {
                Label("רענון מהשרת", systemImage: "arrow.clockwise")
            }
            Button {
                Task { await model.signOut(); if model.state == .signedOut { resetForm() } }
            } label: {
                Label("התנתקות", systemImage: "rectangle.portrait.and.arrow.forward")
            }
        }
    }

    private func resetForm() {
        plate = ""
        km = ""
        note = ""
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
