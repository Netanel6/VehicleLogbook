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
                case .connecting: ProgressView("בודק התחברות…")
                case .unavailable: Text("חיבור Firebase לא הוגדר בסביבה זו.")
                case .signedOut:
                    TextField("כתובת אימייל", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("סיסמה", text: $password).textContentType(.password)
                    Button("כניסת נהג") {
                        Task {
                            let candidate = password
                            password = ""
                            await model.signIn(email: email, password: candidate)
                        }
                    }.disabled(email.isEmpty || password.isEmpty)
                case .ready:
                    if let shift = model.active {
                        Section("משמרת פתוחה") {
                            Text("רכב \(shift.plate)")
                            Text("ק״מ בפתיחה: \(shift.startKm)")
                            shiftInput
                            Button("סגירת משמרת") {
                                Task {
                                    await model.end(odometer: km, note: note)
                                    if model.active == nil { resetForm() }
                                }
                            }
                        }
                    } else {
                        Section("פתיחת משמרת") {
                            TextField("מספר לוחית רישוי", text: $plate).keyboardType(.numberPad)
                            shiftInput
                            Button("פתיחת משמרת") {
                                Task {
                                    await model.start(plate: plate, odometer: km, note: note)
                                    if model.active != nil { resetForm() }
                                }
                            }
                        }
                    }
                    if let serviceRepository {
                        Section {
                            NavigationLink("אירועי שירות") {
                                ServiceEventsView(repository: serviceRepository)
                            }
                        }
                    }
                    sessionActions
                case .blocked: sessionActions
                }
                if model.busy { ProgressView("מתקשר עם השרת…") }
                if let message = model.message { Text(message).accessibilityIdentifier("shift-message") }
            }
            .disabled(model.busy)
            .navigationTitle("יומן רכב")
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task { await model.refresh() }
    }

    private var shiftInput: some View {
        Group {
            TextField("קריאת מד אוץ בק״מ", text: $km).keyboardType(.numberPad)
            TextField("הערה (לא חובה)", text: $note, axis: .vertical)
        }
    }

    private var sessionActions: some View {
        Section {
            Button("רענון מהשרת") { Task { await model.refresh() } }
            Button("התנתקות") {
                Task { await model.signOut(); if model.state == .signedOut { resetForm() } }
            }
        }
    }

    private func resetForm() {
        plate = ""
        km = ""
        note = ""
    }
}
