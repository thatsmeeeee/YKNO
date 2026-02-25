// Project memory: Budeme postupovat cestou CloudKit + TelemetryDeck
import SwiftUI
import CoreLocation

// MARK: - Design Tokens

/// Design System - centrální definice barev, fontů a stylů
/// Používá tmavou kinematickou paletu s modrým akcentem
enum DS {
    // Palette – deep black cinematic base, single cyan accent
    static let bg          = Color(red: 0.04, green: 0.04, blue: 0.06)
    static let surface     = Color(red: 0.10, green: 0.10, blue: 0.13)
    static let accent      = Color(red: 0.22, green: 0.72, blue: 0.96)
    static let accentDim   = Color(red: 0.22, green: 0.72, blue: 0.96).opacity(0.18)
    static let positive    = Color(red: 0.30, green: 0.86, blue: 0.58)
    static let danger      = Color(red: 1.00, green: 0.36, blue: 0.36)
    static let label       = Color.white
    static let labelDim    = Color.white.opacity(0.45)
    static let separator   = Color.white.opacity(0.08)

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
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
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
            .background(DS.accent)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .disabled(isDisabled || isLoading)
        .opacity(isDisabled ? 0.4 : 1.0)
        .scaleEffect(isLoading ? 0.98 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isLoading)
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
                .foregroundColor(DS.label)
                .background(DS.separator)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                )
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1.0)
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
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(offer.plan.destinationName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(DS.label)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(formattedETA(offer.etaSec))
                        Text("·")
                        Text(formattedDistance(offer.distanceMeters))
                    }
                    .font(.system(size: 12))
                    .foregroundColor(DS.labelDim)
                }

                Spacer()

                // Dotted divider
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { _ in
                        Circle().fill(DS.separator).frame(width: 3, height: 3)
                    }
                }
                .padding(.horizontal, 10)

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
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isSelected ? DS.accentDim : DS.separator)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(isSelected ? DS.accent.opacity(0.5) : Color.clear, lineWidth: 0.5)
            )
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
}

// MARK: - PremiumETASlider

/// Slider pro výběr cílového času příjezdu (ETA) s vizuálními značkami
struct PremiumETASlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let etaOptions: [Double]
    let isDisabled: Bool

    private var fillFraction: Double {
        guard range.upperBound > range.lowerBound else { return 0 }
        return (value - range.lowerBound) / (range.upperBound - range.lowerBound)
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
                    .font(DS.mono(28, .light))
                    .foregroundColor(DS.label)
                    .contentTransition(.numericText())
                Text(" min")
                    .font(.system(size: 13))
                    .foregroundColor(DS.labelDim)
            }

            ZStack(alignment: .leading) {
                // Visual track (non-interactive)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.separator).frame(height: 3)
                        Capsule()
                            .fill(DS.accent)
                            .frame(width: max(6, geo.size.width * fillFraction), height: 3)
                            .animation(.interactiveSpring(), value: value)
                    }
                    .frame(maxHeight: .infinity)
                }
                .allowsHitTesting(false)

                // Real slider on top – transparent but full hit-area
                Slider(value: $value, in: range, step: 5)
                    .tint(.clear)
                    .disabled(isDisabled)
                    .accessibilityLabel("Cílový čas příjezdu")
                    .accessibilityValue("\(Int(value)) minut")
            }
            .frame(height: 44)

            GeometryReader { geo in
                let thumbInset: CGFloat = 14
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
    }
}

// MARK: - PremiumStatusBadge

/// Badge zobrazující status s barevným indikátorem
struct PremiumStatusBadge: View {
    let status: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(status.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.2)
                .foregroundColor(color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(status)")
    }
}

// MARK: - Previews

#Preview("Design System Components") {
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
                    value: .constant(25),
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
