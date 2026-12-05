import SwiftUI

struct ServiceEventsView: View {
    let repository: any ServiceEventsRepository
    @State private var events: [ServiceEvent] = []
    @State private var kind = ServiceKind.garage
    @State private var plate = ""
    @State private var place = ""
    @State private var note = ""
    @State private var activity: Activity?
    @State private var notice: VehicleNotice?
    @State private var needsRefresh = true

    private enum Activity: Equatable {
        case loading, arrival, stage(String)
    }

    private var activeEvents: [ServiceEvent] { events.filter { $0.stage != .departed } }
    private var completedEvents: [ServiceEvent] { events.filter { $0.stage == .departed } }

    var body: some View {
        Form {
            if activity == .loading || notice != nil || needsRefresh {
                feedbackSection
            }
            arrivalForm
            if !activeEvents.isEmpty {
                Section("אירועים בטיפול") {
                    ForEach(activeEvents) { event in eventCard(event) }
                }
            }
            if !completedEvents.isEmpty {
                Section("היסטוריית שירות") {
                    ForEach(completedEvents) { event in eventCard(event) }
                }
            }
            if events.isEmpty && !needsRefresh && activity == nil {
                Section("אירועי שירות אחרונים") {
                    Text("אין עדיין אירועי שירות להצגה.").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("אירועי שירות")
        .refreshable { await reload() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await reload() } } label: {
                    Label("רענון מהשרת", systemImage: "arrow.clockwise")
                }
                .disabled(activity != nil)
            }
        }
        .task { await reload() }
    }

    private var feedbackSection: some View {
        Section {
            if activity == .loading || (needsRefresh && notice == nil) {
                ProgressView("טוען אירועים מהשרת…")
            }
            if let notice {
                VehicleNoticeRow(notice: notice).accessibilityIdentifier("service-feedback")
            }
            if needsRefresh && notice != nil && activity == nil {
                Button { Task { await reload() } } label: {
                    Label("רענון וניסיון מחדש", systemImage: "arrow.clockwise")
                }
            }
        }
    }

    private var arrivalForm: some View {
        Section {
            Picker("סוג שירות", selection: $kind) {
                ForEach(ServiceKind.allCases) { kind in Text(kind.title).tag(kind) }
            }
            TextField("מספר לוחית רישוי", text: $plate).keyboardType(.numberPad)
            TextField("מקום השירות", text: $place)
            TextField("הערה (לא חובה)", text: $note, axis: .vertical)
                .lineLimit(1...4)
            if activity == .arrival {
                ProgressView("שומר הגעה ומעדכן את הרשימה…")
            } else {
                VehiclePrimaryButton(title: "רישום הגעה", icon: "location.circle.fill", action: submitArrival)
                    .accessibilityIdentifier("service-record-arrival")
                    .disabled(needsRefresh || activity != nil)
            }
        } header: {
            Text("אירוע שירות חדש")
        } footer: {
            Text("אפשר לרשום אירוע גם כשאין משמרת פתוחה.")
        }
        .disabled(activity != nil)
    }

    private func eventCard(_ event: ServiceEvent) -> some View {
        ServiceEventCard(
            event: event,
            saving: activity == .stage(event.id),
            actionsDisabled: needsRefresh || activity != nil,
            onStage: { stage in
                Task {
                    await perform(.stage(event.id)) {
                        try await repository.updateServiceEvent(event, to: stage)
                        notice = .init(message: "העדכון נשמר.", style: .success)
                        await reloadAfterWrite()
                    }
                }
            }
        )
    }

    private func submitArrival() {
        guard let draft = ServiceDraft(plate: plate, kind: kind, place: place, note: note) else {
            notice = .init(message: "יש להזין לוחית עם 7–8 ספרות, מקום עד 120 תווים והערה עד 500 תווים.",
                           style: .warning)
            return
        }
        Task {
            await perform(.arrival) {
                try await repository.recordArrival(draft)
                plate = ""; place = ""; note = ""
                notice = .init(message: "ההגעה נשמרה.", style: .success)
                await reloadAfterWrite()
            }
        }
    }

    private func reload() async {
        await perform(.loading) {
            let updated = try await repository.serviceEvents()
            try Task.checkCancellation()
            events = updated
            needsRefresh = false
        }
    }

    private func reloadAfterWrite() async {
        do {
            let updated = try await repository.serviceEvents()
            try Task.checkCancellation()
            events = updated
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

private struct ServiceEventCard: View {
    let event: ServiceEvent
    let saving: Bool
    let actionsDisabled: Bool
    let onStage: (ServiceStage) -> Void

    private var milestones: [(stage: ServiceStage, date: Date?)] {
        [(.arrived, event.arrivedAt), (.handedOver, event.handedOverAt),
         (.pickedUp, event.pickedUpAt), (.departed, event.departedAt)]
    }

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
            VStack(alignment: .leading, spacing: 5) {
                Text(event.place).font(.headline)
                Text("\(event.kind.title) · רכב \(event.plate)")
                    .font(.subheadline).foregroundStyle(.secondary)
                Label {
                    Text(statusTitle)
                } icon: {
                    Image(systemName: event.stage == .departed ? "checkmark.circle.fill" : "clock.fill")
                        .foregroundStyle(event.stage == .departed ? Color.green : Color.accentColor)
                }
                .font(.subheadline.weight(.semibold))
            }
            if !event.note.isEmpty { Text(event.note).font(.subheadline) }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(milestones.indices, id: \.self) { index in
                    let milestone = milestones[index]
                    if let date = milestone.date {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(milestone.stage.title).font(.subheadline)
                                Text(date, format: .dateTime.day().month().year().hour().minute())
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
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
