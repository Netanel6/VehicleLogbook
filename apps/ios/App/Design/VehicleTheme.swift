import SwiftUI
import UIKit

/// Shared driver-facing style. Semantic surfaces follow the system appearance;
/// the navy header keeps its contrast in either mode.
enum VehicleTheme {
    static let blue = Color(red: 0.05, green: 0.28, blue: 0.86)
    static let ink = Color(red: 0.04, green: 0.09, blue: 0.24)
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.06, green: 0.08, blue: 0.13, alpha: 1)
            : UIColor(red: 0.95, green: 0.96, blue: 0.99, alpha: 1)
    })
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let outline = Color(uiColor: .separator).opacity(0.38)

    static func date(_ value: Date, date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        var style = Date.FormatStyle(date: date, time: time)
        style.timeZone = TimeZone(identifier: "Asia/Jerusalem") ?? .current
        return value.formatted(style)
    }
}

private struct VehicleKeyboardDismissKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private extension EnvironmentValues {
    var vehicleKeyboardDismiss: (() -> Void)? {
        get { self[VehicleKeyboardDismissKey.self] }
        set { self[VehicleKeyboardDismissKey.self] = newValue }
    }
}

extension View {
    /// Keep focus local to each screen. Dismissing the keyboard never submits a form.
    func vehicleKeyboard(isEditing: Bool, dismiss: @escaping () -> Void) -> some View {
        environment(\.vehicleKeyboardDismiss, isEditing ? dismiss : nil)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if isEditing {
                        Spacer()
                        Button("סיום", action: dismiss)
                            .accessibilityLabel("סגירת מקלדת")
                            .accessibilityIdentifier("vehicle-dismiss-keyboard")
                    }
                }
            }
            .onDisappear(perform: dismiss)
    }
}

private struct VehicleKeyboardBackdrop: View {
    @Environment(\.vehicleKeyboardDismiss) private var dismissKeyboard

    var body: some View {
        if let dismissKeyboard {
            // Handle only background taps, not taps on input or action controls above us.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: dismissKeyboard)
                .accessibilityHidden(true)
        }
    }
}

struct VehiclePage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 15) { content() }
                    .frame(maxWidth: 620)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
                    .background { VehicleKeyboardBackdrop() }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(VehicleTheme.canvas.ignoresSafeArea())
        .tint(VehicleTheme.blue)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct VehicleHero<Content: View>: View {
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: icon)
                .font(.title2.weight(.semibold))
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(19)
        .padding(.bottom, 7)
        .background {
            LinearGradient(colors: [VehicleTheme.ink, Color(red: 0.08, green: 0.19, blue: 0.42)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(alignment: .bottom) {
                    VehicleLane().stroke(VehicleTheme.blue, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                        .overlay(VehicleLane().stroke(.white.opacity(0.75),
                                                     style: StrokeStyle(lineWidth: 1.5, dash: [8, 6])))
                        .frame(height: 32)
                        .opacity(0.53)
                        .accessibilityHidden(true)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay { VehicleKeyboardBackdrop() }
    }
}

private struct VehicleLane: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: -12, y: rect.height * 0.63))
        path.addQuadCurve(to: CGPoint(x: rect.width * 0.55, y: rect.height + 12),
                          control: CGPoint(x: rect.width * 0.18, y: -20))
        return path
    }
}

struct VehicleCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .background(VehicleTheme.surface, in: RoundedRectangle(cornerRadius: 19))
            .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(VehicleTheme.outline) }
    }
}

struct VehicleHeading: View {
    let title: String
    var body: some View {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct VehicleIcon: View {
    let name: String
    var body: some View {
        Image(systemName: name)
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .frame(width: 39, height: 39)
            .background(VehicleTheme.blue.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

struct VehicleShortcut: View {
    let title: String
    let icon: String

    var body: some View {
        VehicleCard {
            VehicleIcon(name: icon)
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct VehicleField<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            content()
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 10)
                .background(VehicleTheme.canvas, in: RoundedRectangle(cornerRadius: 11))
        }
    }
}
