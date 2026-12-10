import ImageIO
import SwiftUI
import UIKit

/// Visible rows share a session cache and fetch at most one preview image.
struct TreatmentPhotoBadge: View {
    let event: ServiceEvent
    let repository: any ServiceEventsRepository
    let version: Int

    @State private var sides: [ServicePhotoSide] = []
    @State private var thumbnail: UIImage?
    @State private var unavailable = false
    @State private var localRetry = 0
    @State private var showingGallery = false

    private var loadKey: String { "\(event.id)/\(version)/\(localRetry)" }

    var body: some View {
        ZStack {
            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            if !sides.isEmpty {
                Button { showingGallery = true } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let thumbnail {
                                Image(uiImage: thumbnail).resizable().scaledToFill()
                            } else {
                                Rectangle().fill(.quaternary)
                                    .overlay(Image(systemName: "photo.on.rectangle"))
                            }
                        }
                        .frame(width: 74, height: 60)
                        .clipped()
                        Text(sides.count == 1 ? "1" : "+\(sides.count - 1)")
                            .monospacedDigit()
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .foregroundStyle(.white)
                            .background(.black.opacity(0.72), in: Capsule())
                            .padding(4)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(sides.count == 1 ? "הצגת תמונה אחת" : "הצגת \(sides.count) תמונות")
                .accessibilityIdentifier("treatment-photos-" + event.id)
            } else if unavailable {
                Button { localRetry += 1 } label: {
                    Image(systemName: "photo.badge.exclamationmark").frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel("התמונות לא נטענו. ניסיון מחדש")
            }
        }
        .task(id: loadKey) { await load() }
        .fullScreenCover(isPresented: $showingGallery) {
            if let cover = sides.first {
                TreatmentGallery(event: event, repository: repository, sides: sides, cover: cover)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
    }

    private func load() async {
        unavailable = false
        do {
            let verified = try await repository.servicePhotoSides(eventID: event.id)
            try Task.checkCancellation()
            sides = verified
            thumbnail = nil
            guard let cover = verified.first else { return }
            let data = try await repository.downloadServicePhoto(cover, eventID: event.id)
            try Task.checkCancellation()
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                   kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceCreateThumbnailWithTransform: true,
                   kCGImageSourceThumbnailMaxPixelSize: 224,
               ] as CFDictionary) {
                thumbnail = UIImage(cgImage: image)
            }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            unavailable = sides.isEmpty
        }
    }
}

private struct TreatmentGallery: View {
    let event: ServiceEvent
    let repository: any ServiceEventsRepository
    let sides: [ServicePhotoSide]
    @State private var selection: ServicePhotoSide
    @Environment(\.dismiss) private var dismiss

    init(event: ServiceEvent, repository: any ServiceEventsRepository, sides: [ServicePhotoSide], cover: ServicePhotoSide) {
        self.event = event
        self.repository = repository
        self.sides = sides
        _selection = State(initialValue: cover)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                VehicleCard {
                    HStack(spacing: 10) {
                        VehicleIcon(name: "photo.stack")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.kind.title).font(.headline)
                            Text("\(event.place) · רכב \(event.plate)")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal)
                TabView(selection: $selection) {
                    ForEach(sides) { side in
                        TreatmentPhotoPage(eventID: event.id, side: side, selected: selection == side, repository: repository)
                            .tag(side)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                if let index = sides.firstIndex(of: selection) {
                    HStack {
                        Button { selection = sides[index - 1] } label: {
                            Label("הקודמת", systemImage: "chevron.backward").labelStyle(.iconOnly)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .disabled(index == 0)
                        Spacer()
                        VStack(spacing: 3) {
                            Text(selection.captureTitle).font(.headline)
                            Text("\(index + 1) מתוך \(sides.count)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { selection = sides[index + 1] } label: {
                            Label("הבאה", systemImage: "chevron.forward").labelStyle(.iconOnly)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .disabled(index + 1 == sides.count)
                    }
                    .padding(8)
                    .background(VehicleTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }
            }
            .padding(.bottom)
            .background(VehicleTheme.canvas.ignoresSafeArea())
            .tint(VehicleTheme.blue)
            .navigationTitle("תמונות הטיפול")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("סגור") { dismiss() } } }
        }
    }
}

private struct TreatmentPhotoPage: View {
    let eventID: String
    let side: ServicePhotoSide
    let selected: Bool
    let repository: any ServiceEventsRepository
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().padding(.horizontal, 8)
                    .accessibilityLabel("תמונת רכב: \(side.captureTitle)")
            } else if failed {
                ContentUnavailableView {
                    Label("התמונה לא נטענה", systemImage: "photo")
                } actions: {
                    Button("ניסיון מחדש") { retry += 1; failed = false }
                }
            } else {
                ProgressView("טוען תמונה…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(selected)/\(retry)") {
            guard selected, image == nil, !failed else { return }
            do {
                let data = try await repository.downloadServicePhoto(side, eventID: eventID)
                try Task.checkCancellation()
                guard let decoded = UIImage(data: data) else { throw ServiceEventError.invalidPhoto }
                image = decoded
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                failed = true
            }
        }
    }
}
