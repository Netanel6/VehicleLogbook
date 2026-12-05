import SwiftUI

struct ServiceEventsView: View {
    let repository: any ServiceEventsRepository
    @State private var events: [ServiceEvent] = []
    @State private var kind = ServiceKind.garage
    @State private var plate = ""
    @State private var place = ""
    @State private var note = ""
    @State private var busy = false
    @State private var message: String?
    @State private var needsRefresh = true

    var body: some View {
        Form {
            Section("דיווח שירות חדש") {
                Picker("סוג שירות", selection: $kind) {
                    ForEach(ServiceKind.allCases) { kind in Text(kind.title).tag(kind) }
                }
                TextField("מספר לוחית רישוי", text: $plate).keyboardType(.numberPad)
                TextField("מקום השירות", text: $place)
                TextField("הערה (לא חובה)", text: $note, axis: .vertical)
                Button("רישום הגעה") {
                    guard let draft = ServiceDraft(plate: plate, kind: kind, place: place, note: note) else {
                        message = "יש להזין לוחית עם 7–8 ספרות, מקום עד 120 תווים והערה עד 500 תווים."
                        return
                    }
                    Task {
                        await perform {
                            try await repository.recordArrival(draft)
                            plate = ""; place = ""; note = ""
                            message = "ההגעה נשמרה בשרת."
                            await reloadAfterWrite()
                        }
                    }
                }.disabled(needsRefresh)
            }
            Section("אירועים שלי") {
                if busy { ProgressView("מתקשר עם השרת…") }
                if let message { Text(message) }
                if events.isEmpty && !needsRefresh && !busy { Text("אין אירועי שירות להצגה.") }
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(event.kind.title + " · " + event.plate).font(.headline)
                        Text(event.place)
                        if !event.note.isEmpty { Text(event.note) }
                        timestamp("הגעה", event.arrivedAt)
                        timestamp("מסירת הרכב", event.handedOverAt)
                        timestamp("קבלת הרכב", event.pickedUpAt)
                        timestamp("יציאת הרכב", event.departedAt)
                        ForEach(event.stage.next, id: \.self) { stage in
                            Button("רישום " + stage.title) {
                                Task {
                                    await perform {
                                        try await repository.updateServiceEvent(event, to: stage)
                                        message = "העדכון נשמר בשרת."
                                        await reloadAfterWrite()
                                    }
                                }
                            }
                            .buttonStyle(.borderless)
                            .disabled(needsRefresh)
                        }
                    }
                }
            }
            Button("רענון מהשרת") { Task { await reload() } }
        }
        .disabled(busy)
        .navigationTitle("אירועי שירות")
        .task { await reload() }
    }

    @ViewBuilder
    private func timestamp(_ label: String, _ date: Date?) -> some View {
        if let date {
            Text("\(label): \(date.formatted(date: .abbreviated, time: .shortened))")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func reload() async {
        await perform {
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
            if !Task.isCancelled { message = "הפעולה נשמרה. רענן כדי לראות את מצב האירועים." }
        }
    }

    private func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do { try await action() }
        catch is CancellationError {}
        catch {
            needsRefresh = true
            message = "הפעולה לא אומתה. רענן מהשרת לפני ניסיון נוסף."
        }
    }
}
