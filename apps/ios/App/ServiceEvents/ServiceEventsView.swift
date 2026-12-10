import CoreTransferable
import StarterCore
import SwiftUI
import UniformTypeIdentifiers

struct ServiceEventsView: View {
    let repository: any ServiceEventsRepository
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var events: [ServiceEvent] = []
    @State private var kind = ServiceKind.garage
    @State private var plate = ""
    @State private var place = ""
    @State private var note = ""
    @State private var arrivalMileage = ""
    @State private var presentedEditor: ServiceEditorRequest?
    @State private var activity: Activity?
    @State private var notice: VehicleNotice?
    @State private var needsRefresh = true
    @State private var draftPhotos: [ServicePhotoSide: Data] = [:]
    @State private var readingPhoto = false
    @State private var arrivalAttempt: ArrivalAttempt?
    @State private var pendingPhotos: PendingPhotoUpload?
    @State private var discardPhotos: PhotoDiscard?
    @State private var confirmLeavingUnverifiedArrival = false
    @State private var photoVersions: [String: Int] = [:]
    @State private var showingArrival = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case plate, place, note, arrivalMileage }

    private struct ArrivalAttempt {
        let eventID: String
        let draft: ServiceDraft
        let photos: [ServicePhotoSide: Data]
    }

    private struct PendingPhotoUpload {
        let eventID: String
        var remaining: [ServicePhotoSide: Data]
    }

    private enum PhotoDiscard { case remain }

    private enum Activity: Equatable {
        case loading, arrival, photos, stage(String)
    }

    private var isSavingArrival: Bool { activity == .arrival || activity == .photos }

    private var activeEvents: [ServiceEvent] { events.filter { $0.stage != .departed } }
    private var completedEvents: [ServiceEvent] { ServiceEvent.completedHistory(in: events) }

    var body: some View {
        VehiclePage {
            if showingArrival {
                VehicleHero(icon: "plus.circle") {
                    Text("אירוע שירות חדש").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("פרטי הטיפול ותמונות הרכב").font(.subheadline)
                }
                if needsRefresh || activity == .loading { feedbackSection }
                arrivalForm
            } else {
                VehicleHero(icon: "wrench.and.screwdriver.fill") {
                    Text("אירועי שירות").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("טיפולים, תיקונים ותיעוד הרכב").font(.subheadline)
                }
                if activity == .loading || notice != nil || needsRefresh { feedbackSection }
                if let pendingPhotos {
                    pendingPhotoSection(pendingPhotos)
                } else {
                    VehiclePrimaryButton(title: "תיעוד אירוע", icon: "plus") { setArrivalForm(true) }
                        .accessibilityIdentifier("service-show-arrival")
                        .disabled(needsRefresh || activity != nil)
                }
                if !activeEvents.isEmpty {
                    ServiceSectionTitle(title: "אירועים בטיפול", count: activeEvents.count)
                    ForEach(activeEvents) { event in VehicleCard { eventCard(event) } }
                }
                historySection
            }
        }
        .id(showingArrival)
        .vehicleKeyboard(isEditing: focusedField != nil) { focusedField = nil }
        .navigationTitle(showingArrival ? "אירוע חדש" : "אירועי שירות")
        .sheet(item: $presentedEditor) { request in
            ServiceEventEditor(request: request) { draft, departureKm in
                guard activity == nil, !needsRefresh else { throw ServiceEventError.changed }
                activity = .stage(request.event.id)
                defer { activity = nil }
                do {
                    try await VehicleDeadline.run(after: .seconds(15)) {
                        if let draft {
                            try await repository.editServiceEvent(request.event, details: draft, departureKm: departureKm)
                        } else {
                            try await repository.updateServiceEvent(request.event, to: .departed, departureKm: departureKm)
                        }
                    }
                    notice = .init(message: "העדכון נשמר.", style: .success)
                    await reloadAfterWrite(eventID: request.event.id)
                } catch {
                    needsRefresh = true
                    notice = .init(message: "לא התקבל אישור לעדכון. רענן את הרשימה לפני ניסיון נוסף.", style: .error)
                    throw error
                }
            }
        }
        .navigationBarBackButtonHidden(showingArrival || isSavingArrival || pendingPhotos != nil || arrivalAttempt != nil)
        .confirmationDialog("לוותר על התמונות שלא נשמרו?", isPresented: Binding(
            get: { discardPhotos != nil },
            set: { if !$0 { discardPhotos = nil } }
        ), titleVisibility: .visible) {
            if discardPhotos != nil {
                Button("ויתור על התמונות", role: .destructive) {
                    pendingPhotos = nil
                    discardPhotos = nil
                    notice = .init(message: "האירוע נשמר. התמונות שלא הועלו הוסרו מהטיוטה.", style: .warning)
                }
            }
            Button("ביטול", role: .cancel) {}
        } message: {
            Text("האירוע עצמו כבר נשמר. הפעולה מבטלת רק את התמונות שעדיין לא אושרו בשרת.")
        }
        .confirmationDialog("לצאת לפני שאישור השמירה התקבל?",
                            isPresented: $confirmLeavingUnverifiedArrival, titleVisibility: .visible) {
            Button("חזרה לרשימה", role: .destructive) {
                arrivalAttempt = nil
                plate = ""; place = ""; note = ""; arrivalMileage = ""
                draftPhotos = [:]
                // An abandoned ambiguous write may still exist; verify before enabling a new arrival.
                needsRefresh = true
                setArrivalForm(false)
            }
            Button("להישאר", role: .cancel) {}
        } message: {
            Text("ייתכן שהאירוע כבר נשמר. רענן את הרשימה ובדוק אם האירוע כבר קיים לפני יצירת אירוע נוסף.")
        }
        .toolbar {
            if showingArrival && !isSavingArrival {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if arrivalAttempt != nil { confirmLeavingUnverifiedArrival = true }
                        else { setArrivalForm(false) }
                    } label: {
                        Label("חזרה", systemImage: "chevron.backward")
                    }
                    .disabled(readingPhoto)
                    .accessibilityIdentifier("service-return-to-list")
                }
            }
            if needsRefresh && notice != nil && activity == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    VehicleRefreshButton { await reload() }
                }
            }
        }
        .task { if needsRefresh && notice == nil { await reload() } }
    }

    @ViewBuilder
    private var historySection: some View {
        let history = completedEvents
        ServiceSectionTitle(title: "היסטוריית טיפולים", count: history.count)
        if history.isEmpty {
            VehicleCard {
                if activity == .loading || (needsRefresh && notice == nil) {
                    ProgressView("טוען היסטוריית טיפולים…")
                } else if needsRefresh {
                    Label("לא ניתן לאמת את היסטוריית הטיפולים. אפשר לנסות לרענן.",
                          systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 12) {
                        VehicleIcon(name: "clock.arrow.circlepath")
                        VStack(alignment: .leading, spacing: 3) {
                            Text("עדיין אין טיפולים שהסתיימו").font(.subheadline.weight(.semibold))
                            Text("לאחר רישום יציאה, הטיפול יופיע כאן.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } else {
            if needsRefresh {
                Label("מוצגים טיפולים מהטעינה האחרונה.", systemImage: "clock")
                .font(.subheadline).foregroundStyle(.secondary)
            }
            if !needsRefresh && activity == nil {
                ShareLink(
                    item: TreatmentHistoryExport(events: history),
                    preview: SharePreview("היסטוריית טיפולים", image: Image(systemName: "tablecells"))
                ) {
                    Label("ייצוא היסטוריית טיפולים ל־Excel", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("driver-treatment-history-export")
            }
            ForEach(history) { event in
                VehicleCard {
                    ServiceHistoryRow(event: event, repository: repository,
                                      photoVersion: photoVersions[event.id, default: 0],
                                      actionsDisabled: needsRefresh || activity != nil,
                                      onEdit: { showEditor(event, closing: false) })
                }
            }
        }
    }

    private var feedbackSection: some View {
        VehicleCard {
            if activity == .loading || (needsRefresh && notice == nil) {
                ProgressView("טוען אירועים מהשרת…")
            }
            if let notice {
                VehicleNoticeRow(notice: notice).accessibilityIdentifier("service-feedback")
            }
        }
    }

    private var arrivalForm: some View {
        VehicleCard {
            VehicleHeading(title: "אירוע שירות חדש")
            Group {
                VehicleField(title: "סוג שירות") {
                    Picker("סוג שירות", selection: $kind) {
                        ForEach(ServiceKind.allCases) { kind in Text(kind.title).tag(kind) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("service-kind")
                }
                VehicleField(title: "מספר לוחית רישוי") {
                    TextField("מספר לוחית רישוי", text: $plate)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .plate)
                }
                VehicleField(title: "מקום השירות") {
                    TextField("מקום השירות", text: $place)
                        .focused($focusedField, equals: .place)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .note }
                }
                VehicleField(title: "מד אוץ בהגעה (ק״מ, לא חובה)") {
                    TextField("מד אוץ בהגעה", text: $arrivalMileage)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .arrivalMileage)
                        .accessibilityIdentifier("service-arrival-km")
                }
                VehicleField(title: "הערה (לא חובה)") {
                    TextField("הערה (לא חובה)", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focusedField, equals: .note)
                }
            }
            .disabled(arrivalAttempt != nil)
            ServicePhotoCapture(photos: $draftPhotos, requestInProgress: $readingPhoto,
                                controlsDisabled: activity != nil || arrivalAttempt != nil)
            if !needsRefresh, let notice {
                VehicleNoticeRow(notice: notice).accessibilityIdentifier("service-feedback")
            }
            if activity == .arrival {
                ProgressView("שומר הגעה…")
            } else {
                VehiclePrimaryButton(title: "רישום הגעה", icon: "location.circle.fill", action: submitArrival)
                    .accessibilityIdentifier("service-record-arrival")
                    .disabled(needsRefresh || activity != nil || readingPhoto)
            }
            Button("סגירת הטופס") { setArrivalForm(false) }
                .font(.subheadline)
                .disabled(readingPhoto || arrivalAttempt != nil)
            Text("אפשר לרשום אירוע גם כשאין משמרת פתוחה.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .disabled(activity != nil)
    }

    private func setArrivalForm(_ visible: Bool) {
        focusedField = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            showingArrival = visible
        }
    }

    private func pendingPhotoSection(_ pending: PendingPhotoUpload) -> some View {
        VehicleCard {
            VehicleHeading(title: "תמונות לאירוע שנשמר")
            if isSavingArrival {
                ProgressView("מעלה את התמונות לאירוע…")
            } else {
                Label("האירוע נשמר. \(pending.remaining.count) תמונות עדיין לא אושרו בשרת.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.medium))
                Text("אפשר לנסות שוב כל עוד המסך פתוח. ניסיון חוזר לא יוצר אירוע נוסף.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    Task { await perform(.photos) { await uploadPendingPhotos() } }
                } label: {
                    Label("ניסיון חוזר להעלאת תמונות", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("service-photo-retry")
                .disabled(activity != nil)
                Button("המשך ללא התמונות שלא נשמרו", role: .destructive) { discardPhotos = .remain }
                    .disabled(activity != nil)
            }
        }
    }

    private func eventCard(_ event: ServiceEvent) -> some View {
        ServiceEventCard(
            event: event,
            repository: repository,
            photoVersion: photoVersions[event.id, default: 0],
            saving: activity == .stage(event.id),
            actionsDisabled: needsRefresh || activity != nil,
            onEdit: { showEditor(event, closing: false) },
            onStage: { stage in
                if stage == .departed {
                    showEditor(event, closing: true)
                    return
                }
                Task {
                    await perform(.stage(event.id)) {
                        try await VehicleDeadline.run(after: .seconds(15)) {
                            try await repository.updateServiceEvent(event, to: stage, departureKm: nil)
                        }
                        notice = .init(message: "העדכון נשמר.", style: .success)
                        await reloadAfterWrite(eventID: event.id)
                    }
                }
            }
        )
    }

    private func showEditor(_ event: ServiceEvent, closing: Bool) {
        focusedField = nil
        presentedEditor = ServiceEditorRequest(event: event, closing: closing)
    }

    private func submitArrival() {
        guard activity == nil, pendingPhotos == nil, !readingPhoto, !needsRefresh else { return }
        focusedField = nil
        let km: Int?
        do { km = try ServiceMileage.parse(arrivalMileage) }
        catch {
            notice = .init(message: "יש להזין מספר שלם בין 0 ל־9,999,999 או להשאיר את השדה ריק.", style: .warning)
            return
        }
        guard let draft = ServiceDraft(plate: plate, kind: kind, place: place, note: note, arrivalKm: km) else {
            notice = .init(message: "יש להזין לוחית עם 7–8 ספרות, מקום עד 120 תווים והערה עד 500 תווים.",
                           style: .warning)
            return
        }
        if let arrivalAttempt, draft != arrivalAttempt.draft {
            notice = .init(message: "שמירת ההגעה הקודמת עדיין לא אושרה. יש לרענן או לנסות שוב עם הפרטים המקוריים.",
                           style: .warning)
            return
        }
        let attempt = arrivalAttempt ?? ArrivalAttempt(
            eventID: String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(20)),
            draft: draft,
            photos: draftPhotos
        )
        arrivalAttempt = attempt
        Task {
            await perform(.arrival) {
                try await VehicleDeadline.run(after: .seconds(15)) {
                    try await repository.recordArrival(attempt.draft, id: attempt.eventID)
                }
                await completeArrival(attempt)
            }
        }
    }

    private func completeArrival(_ attempt: ArrivalAttempt, alreadyListed: Bool = false) async {
        arrivalAttempt = nil
        plate = ""; place = ""; note = ""; arrivalMileage = ""
        showingArrival = false
        draftPhotos = [:]
        notice = .init(message: "ההגעה נשמרה.", style: .success)

        // Arrival is committed independently of attachments. Load its confirmed
        // record while the optional photo batch runs, not after all uploads.
        if !attempt.photos.isEmpty {
            pendingPhotos = PendingPhotoUpload(eventID: attempt.eventID, remaining: attempt.photos)
            activity = .photos
            async let upload: Void = uploadPendingPhotos()
            if !alreadyListed { await reloadAfterWrite(eventID: attempt.eventID) }
            await upload
        } else if !alreadyListed {
            await reloadAfterWrite(eventID: attempt.eventID)
        }
    }

    private func uploadPendingPhotos() async {
        guard let pending = pendingPhotos else { return }
        let uploads = pending.remaining
        await withTaskGroup(of: ServicePhotoSide?.self) { group in
            for (side, jpeg) in uploads {
                group.addTask { @MainActor in
                    do {
                        try await VehicleDeadline.run(after: .seconds(18)) {
                            try await repository.uploadServicePhoto(jpeg, side: side, eventID: pending.eventID)
                        }
                        return side
                    } catch {
                        return nil // Keep only unconfirmed sides for retry, using the same object keys.
                    }
                }
            }
            for await saved in group {
                guard let saved else { continue }
                photoVersions[pending.eventID, default: 0] += 1
                pendingPhotos?.remaining.removeValue(forKey: saved)
            }
        }
        if pendingPhotos?.remaining.isEmpty == true {
            pendingPhotos = nil
            if !needsRefresh {
                notice = .init(message: "האירוע והתמונות נשמרו.", style: .success)
            }
        }
    }

    private func reload() async {
        await perform(.loading) {
            let updated = try await VehicleDeadline.run(after: .seconds(10)) {
                try await repository.serviceEvents()
            }
            try Task.checkCancellation()
            events = updated
            needsRefresh = false
            if let attempt = arrivalAttempt, updated.contains(where: {
                $0.id == attempt.eventID && attempt.draft.matches($0)
            }) {
                await completeArrival(attempt, alreadyListed: true)
            }
        }
    }

    private func reloadAfterWrite(eventID: String) async {
        do {
            let updated = try await VehicleDeadline.run(after: .seconds(8)) {
                try await repository.serviceEvent(id: eventID)
            }
            try Task.checkCancellation()
            events.removeAll { $0.id == updated.id }
            events.append(updated)
            events.sort { lhs, rhs in
                lhs.arrivedAt == rhs.arrivedAt ? lhs.id < rhs.id : lhs.arrivedAt > rhs.arrivedAt
            }
            needsRefresh = false
        } catch {
            needsRefresh = true
            if !Task.isCancelled {
                notice = .init(message: "השמירה הצליחה. הרשימה לא התרעננה, רענן כדי לראות את העדכון.",
                               style: .warning)
            }
        }
    }

    private func perform(_ actionType: Activity, action: () async throws -> Void) async {
        guard activity == nil else { return }
        activity = actionType
        notice = nil
        defer { activity = nil }
        do { try await action() }
        catch is CancellationError {}
        catch {
            needsRefresh = true
            notice = .init(
                message: actionType == .loading
                    ? "לא ניתן לרענן את רשימת האירועים. בדוק את החיבור ונסה שוב."
                    : "לא התקבל אישור שמירה. רענן לפני ניסיון חוזר כדי למנוע כפילות.",
                style: .error
            )
        }
    }
}

private struct ServiceEditorRequest: Identifiable {
    let event: ServiceEvent
    let closing: Bool
    var id: String { event.id }
}

private struct ServiceEventEditor: View {
    let request: ServiceEditorRequest
    let save: (ServiceDraft?, Int?) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    private enum EditorField: Hashable { case place, note, arrival, departure }
    @FocusState private var editorFocus: EditorField?
    @State private var kind: ServiceKind
    @State private var place: String
    @State private var note: String
    @State private var arrival: String
    @State private var departure: String
    @State private var saving = false
    @State private var serverError = false
    @State private var validation: String?

    init(request: ServiceEditorRequest, save: @escaping (ServiceDraft?, Int?) async throws -> Void) {
        self.request = request
        self.save = save
        _kind = State(initialValue: request.event.kind)
        _place = State(initialValue: request.event.place)
        _note = State(initialValue: request.event.note)
        _arrival = State(initialValue: request.event.arrivalKm.map { String($0) } ?? "")
        _departure = State(initialValue: request.event.departureKm.map { String($0) } ?? "")
    }

    private var showDeparture: Bool { request.closing || request.event.stage == .departed }

    var body: some View {
        NavigationStack {
            Form {
                if request.closing {
                    Section {
                        if let km = request.event.arrivalKm { LabeledContent("ק״מ בהגעה", value: km.formatted()) }
                        mileageField("מד אוץ ביציאה (לא חובה)", text: $departure, field: .departure)
                    } footer: {
                        Text("אפשר להשאיר ריק, או להזין ערך שווה לק״מ בהגעה או גבוה ממנו.")
                    }
                } else {
                    Section("פרטי האירוע") {
                        Picker("סוג שירות", selection: $kind) {
                            ForEach(ServiceKind.allCases) { item in Text(item.title).tag(item) }
                        }
                        TextField("מקום השירות", text: $place).focused($editorFocus, equals: .place)
                        TextField("הערה (לא חובה)", text: $note, axis: .vertical)
                            .lineLimit(1...4).focused($editorFocus, equals: .note)
                    }
                    Section("מד אוץ בק״מ") {
                        mileageField("מד אוץ בהגעה (לא חובה)", text: $arrival, field: .arrival)
                        if showDeparture { mileageField("מד אוץ ביציאה (לא חובה)", text: $departure, field: .departure) }
                    }
                }
                if let validation {
                    Text(validation).foregroundStyle(.red)
                }
                if saving { ProgressView("שומר את העדכון…") }
            }
            .disabled(saving || serverError)
            .vehicleKeyboard(isEditing: editorFocus != nil) { editorFocus = nil }
            .navigationTitle(request.closing ? "סיום אירוע שירות" : "עריכת אירוע שירות")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(serverError ? "חזרה" : "ביטול") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(request.closing ? "סיום" : "שמירה", action: submit)
                        .disabled(saving || serverError)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func mileageField(_ title: String, text: Binding<String>, field: EditorField) -> some View {
        TextField(title, text: text).keyboardType(.numberPad).focused($editorFocus, equals: field)
    }

    private func submit() {
        guard !saving, !serverError else { return }
        let start: Int?
        let end: Int?
        do {
            start = request.closing ? request.event.arrivalKm : try ServiceMileage.parse(arrival)
            end = showDeparture ? try ServiceMileage.parse(departure) : nil
        } catch {
            validation = "יש להזין מספר שלם בין 0 ל־9,999,999 או להשאיר את השדה ריק."
            return
        }
        guard ServiceMileage.valid(arrival: start, departure: end) else {
            validation = "ק״מ ביציאה לא יכול להיות נמוך מהק״מ בהגעה."
            return
        }
        let draft = request.closing ? nil : ServiceDraft(plate: request.event.plate, kind: kind,
                                                          place: place, note: note, arrivalKm: start)
        guard request.closing || draft != nil else {
            validation = "יש להזין מקום עד 120 תווים והערה עד 500 תווים."
            return
        }
        if let draft, draft.matches(request.event), end == request.event.departureKm {
            dismiss()
            return
        }
        validation = nil
        editorFocus = nil
        saving = true
        Task {
            defer { saving = false }
            do {
                try await save(draft, end)
                dismiss()
            } catch {
                serverError = true
                validation = "לא התקבל אישור מהשרת. חזור לרשימה ורענן לפני ניסיון נוסף."
            }
        }
    }
}

private struct ServiceSectionTitle: View {
    let title: String
    let count: Int

    var body: some View {
        HStack {
            VehicleHeading(title: title)
            Text(count.formatted())
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(VehicleTheme.surface, in: Capsule())
                .accessibilityLabel("\(count) אירועים")
        }
    }
}

private extension ServiceKind {
    var symbol: String {
        switch self {
        case .garage: "wrench.and.screwdriver"
        case .wash: "drop"
        case .tires: "circle.circle"
        case .fuelDevice: "fuelpump"
        case .other: "ellipsis"
        }
    }
}

private struct ServiceEventCard: View {
    let event: ServiceEvent
    let repository: any ServiceEventsRepository
    let photoVersion: Int
    let saving: Bool
    let actionsDisabled: Bool
    let onEdit: () -> Void
    let onStage: (ServiceStage) -> Void

    private func actionTitle(_ stage: ServiceStage) -> String {
        switch stage {
        case .arrived: "רישום הגעה"
        case .handedOver: "רישום מסירת הרכב"
        case .pickedUp: "רישום קבלת הרכב"
        case .departed: "רישום יציאה"
        }
    }

    private var statusTitle: String {
        switch event.stage {
        case .arrived: "הגעה נרשמה"
        case .handedOver: "הרכב נמסר"
        case .pickedUp: "הרכב התקבל"
        case .departed: "האירוע הסתיים"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                VehicleIcon(name: event.kind.symbol)
                VStack(alignment: .leading, spacing: 5) {
                    Text(event.kind.title).font(.headline)
                    Text("\(event.place) · רכב \(event.plate)")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Label {
                        Text(statusTitle)
                    } icon: {
                        Image(systemName: event.stage == .departed ? "checkmark.circle.fill" : "clock.fill")
                            .foregroundStyle(event.stage == .departed ? Color.green : Color.accentColor)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(VehicleTheme.canvas, in: Capsule())
                }
                Spacer(minLength: 0)
                TreatmentPhotoBadge(event: event, repository: repository, version: photoVersion)
            }
            DisclosureGroup("זמנים ופרטי האירוע") {
                ServiceEventDetails(event: event)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                Button(action: onEdit) { Label("עריכת פרטים", systemImage: "pencil") }
                    .disabled(actionsDisabled)
            }
            .font(.subheadline)
            if saving {
                ProgressView("שומר את עדכון האירוע…")
            } else if let next = event.stage.next.first {
                VehiclePrimaryButton(title: actionTitle(next), icon: "checkmark.circle") { onStage(next) }
                    .disabled(actionsDisabled)
                if event.stage.next.dropFirst().contains(.departed) {
                    Button("יציאה ללא מסירת הרכב") { onStage(.departed) }
                        .buttonStyle(.bordered)
                        .disabled(actionsDisabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7)
        .accessibilityIdentifier("service-event-" + event.id)
    }
}

private struct ServiceHistoryRow: View {
    let event: ServiceEvent
    let repository: any ServiceEventsRepository
    let photoVersion: Int
    let actionsDisabled: Bool
    let onEdit: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            DisclosureGroup {
                ServiceEventDetails(event: event)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                Button(action: onEdit) { Label("עריכת פרטים", systemImage: "pencil") }
                    .disabled(actionsDisabled)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    VehicleIcon(name: event.kind.symbol)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(event.kind.title).font(.headline).foregroundStyle(.primary)
                        Text("\(event.place) · רכב \(event.plate)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let departedAt = event.departedAt {
                            Text(VehicleTheme.date(departedAt, date: .numeric, time: .shortened))
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("מועד סיום לא תועד").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 3)
            }
            .accessibilityIdentifier("service-history-" + event.id)
            TreatmentPhotoBadge(event: event, repository: repository, version: photoVersion)
        }
    }
}

private struct ServiceEventDetails: View {
    let event: ServiceEvent

    private var milestones: [(stage: ServiceStage, date: Date?)] {
        [(.arrived, event.arrivedAt), (.handedOver, event.handedOverAt),
         (.pickedUp, event.pickedUpAt), (.departed, event.departedAt)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let km = event.arrivalKm { Label("ק״מ בהגעה: \(km.formatted())", systemImage: "gauge.with.dots.needle.50percent") }
            if let km = event.departureKm { Label("ק״מ ביציאה: \(km.formatted())", systemImage: "gauge.with.dots.needle.50percent") }
            ForEach(milestones.indices, id: \.self) { index in
                let milestone = milestones[index]
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: milestone.date == nil ? "circle" : "checkmark.circle.fill")
                        .foregroundStyle(milestone.date == nil ? Color.secondary : Color.accentColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(milestone.stage.title).font(.subheadline.weight(.medium))
                        Text(milestone.date.map { VehicleTheme.date($0, date: .numeric, time: .shortened) } ?? "לא תועד")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if !event.note.isEmpty {
                Text(event.note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(VehicleTheme.canvas, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct TreatmentHistoryExport: Transferable {
    typealias Workbook = VehicleHistoryWorkbook

    let rows: [[Workbook.Cell]]

    init(events: [ServiceEvent]) {
        rows = events.map { event in
            [
                .text(event.plate), .text(event.kind.title), .text(event.place),
                .date(event.arrivedAt), event.handedOverAt.map(Workbook.Cell.date) ?? .blank,
                event.pickedUpAt.map(Workbook.Cell.date) ?? .blank,
                event.departedAt.map(Workbook.Cell.date) ?? .blank,
                event.arrivalKm.map(Workbook.Cell.number) ?? .blank,
                event.departureKm.map(Workbook.Cell.number) ?? .blank,
                event.note.isEmpty ? .blank : .text(event.note),
            ]
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "xlsx") ?? .spreadsheet) { item in
            try Task.checkCancellation()
            let data = try Workbook.make(
                sheetName: "טיפולים",
                title: "היסטוריית טיפולים",
                summary: "טיפולים שהסתיימו · \(item.rows.count) רשומות · שעון ישראל",
                columns: [
                    .init("לוחית רישוי", width: 16), .init("סוג טיפול", width: 18),
                    .init("מקום הטיפול", width: 30), .init("הגעה", width: 25),
                    .init("מסירת רכב", width: 25), .init("קבלת רכב", width: 25),
                    .init("יציאה", width: 25), .init("ק״מ בהגעה", width: 16),
                    .init("ק״מ ביציאה", width: 16), .init("הערה", width: 48),
                ],
                rows: item.rows
            )
            try Task.checkCancellation()
            let url = try Workbook.stageForSharing(data, report: .treatments)
            return SentTransferredFile(url, allowAccessingOriginalFile: false)
        }
    }
}
