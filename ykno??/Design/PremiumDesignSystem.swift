// Project memory: Budeme postupovat cestou CloudKit + TelemetryDeck
import SwiftUI
import CoreLocation

#if canImport(UIKit)
import UIKit
#endif

// MARK: - Design Tokens

/// Design System - centrální definice barev, fontů a stylů
/// Používá tmavou kinematickou paletu s modrým akcentem
enum DS {
    // Palette – blue-black base
    static let background  = Color(red: 0.02, green: 0.02, blue: 0.06)
    static let surface     = Color(red: 0.05, green: 0.05, blue: 0.10)
    static let surface2    = Color(red: 0.06, green: 0.06, blue: 0.13)
    static let border      = Color(red: 0.09, green: 0.10, blue: 0.16)
    static let border2     = Color(red: 0.12, green: 0.13, blue: 0.21)
    static let accent      = Color(red: 0.31, green: 0.56, blue: 0.97)
    static let accentDim   = Color(red: 0.10, green: 0.16, blue: 0.29)
    static let textPrimary = Color(red: 0.91, green: 0.92, blue: 0.97)
    static let textSecondary = Color(red: 0.35, green: 0.36, blue: 0.48)
    static let textTertiary = Color(red: 0.19, green: 0.20, blue: 0.29)

    // Backwards-compatible aliases
    static let bg          = background
    static let positive    = Color(red: 0.30, green: 0.86, blue: 0.58)
    static let danger      = Color(red: 1.00, green: 0.36, blue: 0.36)
    static let label       = textPrimary
    static let labelDim    = textSecondary
    static let separator   = border

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    // backwards-compat aliases
    static let primary       = accent
    static let secondary     = Color(red: 0.95, green: 0.4, blue: 0.7)
    static let tertiary      = positive
    static let dark          = bg
    static let darkSecondary = surface
    static let gradient1     = LinearGradient(
        colors: [accent, positive], startPoint: .leading, endPoint: .trailing
    )
}

enum PremiumColors {
    static let primary       = DS.accent
    static let secondary     = DS.secondary
    static let tertiary      = DS.positive
    static let dark          = DS.bg
    static let darkSecondary = DS.surface
    static let gradient1     = DS.gradient1
}

// MARK: - Glass Card

/// Modifier pro skleněný efekt s rozmazaným pozadím
/// - Parameter cornerRadius: Poloměr zaoblení rohů (výchozí 18)
struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(DS.surface)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(DS.border2, lineWidth: 0.5)
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius))
    }
}

// MARK: - Press feedback

private enum ButtonHaptics {
    static func impact() {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred(intensity: 0.75)
        #endif
    }
}

private struct PressFeedbackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressFeedbackBody(configuration: configuration)
    }

    private struct PressFeedbackBody: View {
        let configuration: Configuration
        @State private var didFire = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
                .brightness(configuration.isPressed ? -0.02 : 0)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { _, isPressed in
                    if isPressed {
                        guard !didFire else { return }
                        didFire = true
                        ButtonHaptics.impact()
                    } else {
                        didFire = false
                    }
                }
        }
    }
}

// MARK: - PremiumTimerGauge

/// Prémiový časovač s kruhovým progress barem a ovládacími tlačítky
/// Zobrazuje zbývající čas, stav (PAUSED/EN ROUTE/READY) a progress
struct PremiumTimerGauge: View {
    let remainingTime: TimeInterval
    let totalDuration: TimeInterval
    let isRunning: Bool
    var isPaused: Bool = false
    var onPause: (() -> Void)? = nil
    var onStop: (() -> Void)? = nil

    private var progress: Double {
        guard totalDuration > 0 else { return 0 }
        return max(0, min(1, 1 - remainingTime / totalDuration))
    }

    private var displayTime: String {
        let total = max(Int(remainingTime.rounded()), 0)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(displayTime)
                    .font(DS.mono(52, .thin))
                    .tracking(4)
                    .foregroundColor(DS.label)
                    .contentTransition(.numericText())
                    .accessibilityLabel("Zbývající čas: \(displayTime)")

                Text(isPaused ? "PAUSED" : (isRunning ? "EN ROUTE" : "READY"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2.5)
                    .foregroundColor(isPaused ? DS.accent : DS.labelDim)
            }
            .padding(.top, 20)
            .padding(.bottom, 16)

            // Thin runway progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.separator)
                    Capsule()
                        .fill(isPaused ? DS.accent.opacity(0.5) : DS.accent)
                        .frame(width: geo.size.width * progress)
                        .animation(.linear(duration: 0.5), value: progress)
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 20)

            // Pause + Stop pills
            if onPause != nil || onStop != nil {
                HStack(spacing: 10) {
                    if let onPause = onPause {
                        Button(action: onPause) {
                            HStack(spacing: 6) {
                                Image(systemName: isPaused ? "play.fill" : "pause.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(isPaused ? "Resume" : "Pause")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundColor(isPaused ? DS.accent : DS.label)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(isPaused ? DS.accentDim : DS.separator))
                            .overlay(
                                Capsule().strokeBorder(
                                    isPaused ? DS.accent.opacity(0.5) : Color.clear,
                                    lineWidth: 0.5
                                )
                            )
                        }
                        .accessibilityLabel(isPaused ? "Pokračovat" : "Pozastavit")
                        .animation(.easeInOut(duration: 0.18), value: isPaused)
                    }

                    if let onStop = onStop {
                        Button(action: onStop) {
                            HStack(spacing: 6) {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Stop")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundColor(DS.danger)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(DS.danger.opacity(0.12)))
                        }
                        .accessibilityLabel("Zastavit relaci")
                    }
                }
                .padding(.top, 14)
            }

            Spacer().frame(height: 18)
        }
        .glassCard(cornerRadius: 20)
        .padding(.horizontal, 16)
    }
}

// MARK: - PremiumPrimaryButton

/// Primární akční tlačítko s podporou loading stavu
/// - Parameters:
///   - title: Text tlačítka
///   - isLoading: Zobrazit loading indikátor
///   - isDisabled: Deaktivovat tlačítko
///   - action: Akce po kliknutí
struct PremiumPrimaryButton: View {
    let title: String
    let isLoading: Bool
    let isDisabled: Bool
    let action: () -> Void
    @State private var shimmerProgress: CGFloat = -0.8

    var body: some View {
        Button(action: action) {
            Group {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView().progressViewStyle(.circular).tint(DS.bg)
                        Text(title)
                    }
                } else {
                    Text(title)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(DS.bg)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(DS.accent)
                    .overlay(alignment: .top) {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.12),
                                        .clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .blur(radius: 0.6)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(DS.border2.opacity(0.35), lineWidth: 0.5)
                    )
                    .overlay {
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            Color.white.opacity(0.06),
                                            Color.white.opacity(0.16),
                                            Color.white.opacity(0.06),
                                            .clear
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: geo.size.width * 0.55)
                                .blur(radius: 10)
                                .rotationEffect(.degrees(10))
                                .offset(x: geo.size.width * shimmerProgress)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .allowsHitTesting(false)
                    }
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(isDisabled || isLoading)
        .opacity(isDisabled ? 0.4 : 1.0)
        .scaleEffect(isLoading ? 0.98 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isLoading)
        .onAppear {
            shimmerProgress = -0.8
            withAnimation(.easeInOut(duration: 3.2).delay(1.2).repeatForever(autoreverses: false)) {
                shimmerProgress = 1.8
            }
        }
        .buttonStyle(PressFeedbackButtonStyle())
        .accessibilityLabel(title)
        .accessibilityHint(isLoading ? "Načítání" : "")
    }
}

// MARK: - PremiumSecondaryButton

/// Sekundární tlačítko s transparentním pozadím a okrajem
struct PremiumSecondaryButton: View {
    let title: String
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(DS.textSecondary)
                .background(DS.surface2)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(DS.border2, lineWidth: 0.5)
                )
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1.0)
        .buttonStyle(PressFeedbackButtonStyle())
        .accessibilityLabel(title)
    }
}

// MARK: - PremiumOfferCard

/// Karta s nabídkou trasy zobrazující destinaci, ETA, vzdálenost a časové pásmo
struct PremiumOfferCard: View {
    let offer: RouteOffer
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(DS.accentDim)
                    .frame(width: 36, height: 36)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(DS.border2, lineWidth: 0.5)
                    )
                    .overlay {
                        Image(systemName: placeIcon(for: offer.plan.destinationName))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(placeIconColor(for: offer.plan.destinationName))
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(offer.plan.destinationName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(DS.label)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(formattedETA(offer.etaSec))
                        Text("·")
                        Text(formattedDistance(offer.distanceMeters))
                        Text("·")
                        HStack(spacing: 3) {
                            Image(systemName: "eurosign")
                                .font(.system(size: 9, weight: .semibold))
                            Text("~€\(estimatedReward(offer))")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(DS.positive.opacity(0.8))
                    }
                    .font(.system(size: 12))
                    .foregroundColor(DS.labelDim)
                }

                Spacer()

                Text(etaBandLabel(offer.etaBand))
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundColor(etaBandColor(offer.etaBand))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(etaBandColor(offer.etaBand).opacity(0.12))
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? DS.accentDim : DS.surface2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? DS.accent : DS.border, lineWidth: 0.5)
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Rectangle()
                        .fill(DS.accent)
                        .frame(width: 3)
                        .clipShape(
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        )
                        .padding(.vertical, 5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
        .accessibilityLabel("\(offer.plan.destinationName), \(formattedETA(offer.etaSec)), \(formattedDistance(offer.distanceMeters))")
        .accessibilityHint(isSelected ? "Vybráno" : "Klepněte pro výběr")
    }

    private func formattedETA(_ v: TimeInterval) -> String {
        "\(max(1, Int((v / 60).rounded()))) min"
    }
    private func formattedDistance(_ v: CLLocationDistance) -> String {
        v >= 1000 ? String(format: "%.1f km", v / 1000) : "\(Int(v)) m"
    }
    private func etaBandLabel(_ b: ETABand) -> String {
        switch b { case .short: return "SHORT"; case .medium: return "MED"; case .long: return "LONG" }
    }
    private func etaBandColor(_ b: ETABand) -> Color {
        switch b {
        case .short:  return Color(red: 1.0, green: 0.62, blue: 0.2)
        case .medium: return DS.positive
        case .long:   return DS.accent
        }
    }
    private func placeIcon(for destinationName: String) -> String {
        let name = destinationName.folding(options: .diacriticInsensitive, locale: .current).lowercased()

        if name.contains("gym") || name.contains("fitness") || name.contains("sport") {
            return "dumbbell.fill"
        }
        if name.contains("park") || name.contains("garden") || name.contains("forest") {
            return "tree.fill"
        }
        if name.contains("museum") || name.contains("gallery") || name.contains("theatre") || name.contains("theater") || name.contains("cinema") {
            return "building.columns.fill"
        }
        if name.contains("station") || name.contains("metro") || name.contains("airport") || name.contains("tram") {
            return "tram.fill"
        }
        if name.contains("mall") || name.contains("shop") || name.contains("market") || name.contains("store") {
            return "bag.fill"
        }
        if name.contains("restaurant") || name.contains("bistro") || name.contains("bar") || name.contains("cafe") || name.contains("coffee") {
            return "fork.knife"
        }
        return "mappin.and.ellipse"
    }

    private func placeIconColor(for destinationName: String) -> Color {
        let name = destinationName.folding(options: .diacriticInsensitive, locale: .current).lowercased()

        if name.contains("park") || name.contains("garden") || name.contains("forest") {
            return DS.positive
        }
        if name.contains("restaurant") || name.contains("bistro") || name.contains("bar") || name.contains("cafe") || name.contains("coffee") {
            return Color(red: 1.0, green: 0.62, blue: 0.2)
        }
        return DS.accent
    }

    private func estimatedReward(_ offer: RouteOffer) -> Int {
        max(1, Int(offer.priceEstimate.rounded()))
    }
}

// MARK: - PremiumETASlider

/// Slider pro výběr cílového času příjezdu (ETA) s vizuálními značkami
struct PremiumETASlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let etaOptions: [Double]
    let isDisabled: Bool

    private let thumbSize: CGFloat = 22

    private var fillFraction: Double {
        guard range.upperBound > range.lowerBound else { return 0 }
        let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return max(0, min(1, fraction))
    }

    private func valueForLocation(_ x: CGFloat, width: CGFloat) -> Double {
        guard range.upperBound > range.lowerBound else { return range.lowerBound }
        let trackInset = thumbSize / 2
        let trackWidth = max(1, width - thumbSize)
        let clampedX = min(max(x, trackInset), trackInset + trackWidth)
        let fraction = Double((clampedX - trackInset) / trackWidth)
        return range.lowerBound + fraction * (range.upperBound - range.lowerBound)
    }

    private func snappedValue(_ raw: Double) -> Double {
        let clamped = min(max(raw, range.lowerBound), range.upperBound)
        let validOptions = etaOptions.filter { range.contains($0) }
        if let nearest = validOptions.min(by: { abs($0 - clamped) < abs($1 - clamped) }) {
            return nearest
        }

        let step: Double = 5
        let relative = (clamped - range.lowerBound) / step
        return (relative.rounded() * step) + range.lowerBound
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("TARGET ETA")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2)
                    .foregroundColor(DS.labelDim)
                Spacer()
                Text("\(Int(value))")
                    .font(.system(size: 24, weight: .semibold, design: .default))
                    .foregroundColor(DS.label)
                    .contentTransition(.numericText())
                Text(" min")
                    .font(.system(size: 13))
                    .foregroundColor(DS.labelDim)
            }

            GeometryReader { geo in
                let trackInset = thumbSize / 2
                let trackWidth = max(1, geo.size.width - thumbSize)
                let thumbX = trackInset + CGFloat(fillFraction) * trackWidth

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(DS.separator)
                        .frame(height: 4)
                        .padding(.horizontal, trackInset)

                    Capsule()
                        .fill(DS.accent)
                        .frame(width: max(8, thumbX - trackInset), height: 4)
                        .padding(.leading, trackInset)
                        .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.82), value: value)
                    Circle()
                        .fill(Color.white)
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay {
                            Circle()
                                .fill(DS.accent.opacity(isDisabled ? 0.45 : 1.0))
                                .frame(width: 7, height: 7)
                        }
                        .position(x: thumbX, y: geo.size.height / 2)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard !isDisabled else { return }
                            let raw = valueForLocation(gesture.location.x, width: geo.size.width)
                            withAnimation(.interactiveSpring(response: 0.2, dampingFraction: 0.84)) {
                                value = snappedValue(raw)
                            }
                        }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cílový čas příjezdu")
                .accessibilityValue("\(Int(value)) minut")
            }
            .frame(height: 44)

            GeometryReader { geo in
                let thumbInset = thumbSize / 2
                let trackWidth = geo.size.width - thumbInset * 2
                ForEach(etaOptions, id: \.self) { opt in
                    let fraction = (opt - range.lowerBound) / (range.upperBound - range.lowerBound)
                    let x = thumbInset + fraction * trackWidth
                    let isActive = abs(value - opt) < 2.5
                    VStack(spacing: 4) {
                        Capsule()
                            .fill(isActive ? DS.accent : DS.separator)
                            .frame(width: 2, height: 8)
                        Text("\(Int(opt))")
                            .font(.system(size: 9))
                            .foregroundColor(isActive ? DS.accent : DS.labelDim)
                    }
                    .frame(width: 28)
                    .offset(x: x - 14, y: 0)
                }
            }
            .frame(height: 28)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(DS.surface2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(DS.border, lineWidth: 0.5)
        )
    }
}

// MARK: - PremiumStatusBadge

/// Badge zobrazující status s barevným indikátorem
struct PremiumStatusBadge: View {
    let status: String
    let color: Color
    @State private var pulsing = false
    @State private var pausedBlink = false

    private var normalizedStatus: String {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isRunning: Bool {
        normalizedStatus.contains("running") || normalizedStatus.contains("en route")
    }

    private var isPaused: Bool {
        normalizedStatus.contains("paused")
    }

    private var isDone: Bool {
        normalizedStatus.contains("done") || normalizedStatus.contains("completed")
    }

    private var badgeBackground: Color {
        if isPaused { return Color(red: 0.12, green: 0.10, blue: 0.03) }
        if isRunning || isDone { return DS.accentDim }
        return DS.surface2
    }

    private var badgeTextColor: Color {
        if isPaused { return Color(red: 0.75, green: 0.63, blue: 0.31) }
        if isRunning || isDone { return DS.accent }
        return DS.textSecondary
    }

    private var shouldPulse: Bool {
        isRunning
    }

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if shouldPulse {
                    Circle()
                        .fill(DS.accent.opacity(pulsing ? 0 : 0.5))
                        .frame(width: 14, height: 14)
                        .scaleEffect(pulsing ? 1.0 : 0.6)
                        .animation(
                            .easeInOut(duration: 1.6).repeatForever(autoreverses: true),
                            value: pulsing
                        )
                }

                Circle()
                    .fill(isPaused ? Color(red: 0.75, green: 0.63, blue: 0.31) : badgeTextColor)
                    .frame(width: 6, height: 6)
                    .opacity(isPaused ? (pausedBlink ? 0.25 : 1.0) : 1.0)
                    .animation(
                        isPaused ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default,
                        value: pausedBlink
                    )
            }
            Text(status.uppercased())
                .font(.system(size: 11, weight: .medium))
                .tracking(0.66)
                .foregroundColor(badgeTextColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(badgeBackground)
        .clipShape(Capsule())
        .overlay(
            Capsule().strokeBorder(DS.border, lineWidth: 0.5)
        )
        .onAppear {
            pulsing = shouldPulse
            pausedBlink = isPaused
        }
        .onChange(of: status) { _, _ in
            pulsing = shouldPulse
            pausedBlink = isPaused
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(status)")
    }
}

// MARK: - Previews

private struct PremiumDesignSystemPreviewHost: View {
    @State private var previewETA: Double = 25

    var body: some View {
        ZStack {
            DS.bg.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    // Timer Gauge
                    PremiumTimerGauge(
                        remainingTime: 180,
                        totalDuration: 300,
                        isRunning: true,
                        isPaused: false,
                        onPause: {},
                        onStop: {}
                    )

                    // Buttons
                    VStack(spacing: 12) {
                        PremiumPrimaryButton(
                            title: "Start Route",
                            isLoading: false,
                            isDisabled: false,
                            action: {}
                        )

                        PremiumSecondaryButton(
                            title: "Cancel",
                            isDisabled: false,
                            action: {}
                        )
                    }
                    .padding(.horizontal, 16)

                    // Status Badges
                    HStack(spacing: 12) {
                        PremiumStatusBadge(status: "Active", color: DS.positive)
                        PremiumStatusBadge(status: "Paused", color: DS.accent)
                        PremiumStatusBadge(status: "Error", color: DS.danger)
                    }

                    // ETA Slider Preview
                    PremiumETASlider(
                        value: $previewETA,
                        range: 10...60,
                        etaOptions: [10, 20, 30, 40, 50, 60],
                        isDisabled: false
                    )
                    .padding(.horizontal, 16)
                    .glassCard()
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 24)
            }
        }
    }
}

#Preview("Design System Components") {
    PremiumDesignSystemPreviewHost()
}
