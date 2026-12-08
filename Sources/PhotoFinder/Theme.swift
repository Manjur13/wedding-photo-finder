import SwiftUI
import AppKit

enum Theme {
    static let rose = Color(red: 0.91, green: 0.27, blue: 0.47)
    static let plum = Color(red: 0.52, green: 0.24, blue: 0.78)
    static let gold = Color(red: 0.98, green: 0.70, blue: 0.36)
    static let whatsapp = Color(red: 0.15, green: 0.78, blue: 0.40)

    static let brand = LinearGradient(colors: [rose, plum], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let warm = LinearGradient(colors: [gold, rose], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let whatsappGradient = LinearGradient(colors: [Color(red: 0.20, green: 0.85, blue: 0.45), Color(red: 0.07, green: 0.62, blue: 0.40)],
                                                 startPoint: .top, endPoint: .bottom)

    static func personColor(_ hue: Double) -> LinearGradient {
        LinearGradient(colors: [Color(hue: hue, saturation: 0.6, brightness: 0.95),
                                Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.8)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass on macOS 26+, frosted material before that.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint), in: shape)
        } else {
            self
                .background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        }
    }

    func softCard(cornerRadius: CGFloat = 14) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(.quinary))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.separator.opacity(0.5), lineWidth: 0.5))
    }
}

// MARK: - Buttons

struct GradientButtonStyle: ButtonStyle {
    var gradient: LinearGradient = Theme.brand
    var glow: Color = Theme.rose
    var large = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 15 : 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 22 : 15)
            .padding(.vertical, large ? 12 : 8)
            .background(gradient, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
            .shadow(color: glow.opacity(isEnabled ? 0.35 : 0), radius: 10, y: 4)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct CircleIconButtonStyle: ButtonStyle {
    var size: CGFloat = 34
    @Environment(\.isEnabled) private var isEnabled
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.42, weight: .semibold))
            .frame(width: size, height: size)
            .background(Circle().fill(.primary.opacity(hover ? 0.14 : 0.07)))
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25), value: configuration.isPressed)
            .onHover { hover = $0 }
    }
}

// MARK: - Small pieces

struct SectionLabel: View {
    let text: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            Spacer()
            trailing
        }
        .padding(.horizontal, 4)
    }
}

struct Avatar: View {
    let image: NSImage?
    var size: CGFloat = 44
    var hue: Double = 0.95
    var ring: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().fill(Theme.personColor(hue))
            Group {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "person.fill").font(.system(size: size * 0.45)).foregroundStyle(.white)
                }
            }
            .frame(width: size - ring * 2 - 2, height: size - ring * 2 - 2)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
        }
        .frame(width: size, height: size)
    }
}

/// Soft blurred color blobs used behind hero screens.
struct AuroraBackground: View {
    var intensity: Double = 1

    var body: some View {
        ZStack {
            Circle().fill(Theme.rose.opacity(0.22 * intensity)).frame(width: 520).blur(radius: 120).offset(x: -220, y: -180)
            Circle().fill(Theme.plum.opacity(0.20 * intensity)).frame(width: 480).blur(radius: 120).offset(x: 260, y: -120)
            Circle().fill(Theme.gold.opacity(0.16 * intensity)).frame(width: 420).blur(radius: 120).offset(x: 40, y: 260)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

func formatDuration(_ seconds: Double) -> String {
    let s = Int(seconds.rounded())
    if s < 60 { return "less than a minute" }
    let m = (s + 30) / 60
    if m < 60 { return "about \(m) min" }
    return "about \(m / 60) h \(m % 60) min"
}

extension Int {
    var formatted: String { NumberFormatter.localizedString(from: NSNumber(value: self), number: .decimal) }
}
