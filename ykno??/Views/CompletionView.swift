import CoreHaptics
import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Confetti (CAEmitterLayer)
// ─────────────────────────────────────────────────────────────────────────────

#if canImport(UIKit)
import UIKit
import QuartzCore

private final class ConfettiEmitterView: UIView {

    func burst() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }

        let emitter = CAEmitterLayer()
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.height * 0.40)
        emitter.emitterShape    = .circle
        emitter.emitterSize     = CGSize(width: 6, height: 6)
        emitter.renderMode      = .unordered

        emitter.emitterCells = paletteColors().map { color in
            let cell = CAEmitterCell()
            cell.contents       = squareCGImage()
            cell.color          = color.cgColor
            cell.birthRate      = 18
            cell.lifetime       = 1.5
            cell.lifetimeRange  = 0.45
            cell.velocity       = 340
            cell.velocityRange  = 150
            cell.emissionRange  = .pi * 2
            cell.spin           = 4.5
            cell.spinRange      = 6.0
            cell.scale          = 0.09
            cell.scaleRange     = 0.05
            cell.scaleSpeed     = -0.032
            cell.alphaSpeed     = -0.52
            cell.yAcceleration  = 250
            return cell
        }

        layer.addSublayer(emitter)

        // Stop emitting after 0.52 s — particles coast & fade naturally
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) {
            emitter.birthRate = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) {
            emitter.removeFromSuperlayer()
        }
    }

    private func paletteColors() -> [UIColor] {[
        UIColor(red: 0.22, green: 0.72, blue: 0.96, alpha: 1.0), // DS.accent cyan
        UIColor(red: 0.30, green: 0.86, blue: 0.58, alpha: 1.0), // DS.positive green
        UIColor.white,
        UIColor(red: 1.00, green: 0.85, blue: 0.35, alpha: 1.0), // gold
        UIColor(red: 0.22, green: 0.72, blue: 0.96, alpha: 0.65),
    ]}

    private func squareCGImage(size: CGFloat = 7) -> CGImage? {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { _ in
            UIColor.white.setFill()
            UIBezierPath(
                roundedRect: CGRect(origin: .zero, size: CGSize(width: size, height: size)),
                cornerRadius: 1.5
            ).fill()
        }.cgImage
    }
}

private struct ConfettiOverlay: UIViewRepresentable {
    let trigger: Bool

    func makeUIView(context: Context) -> ConfettiEmitterView {
        let v = ConfettiEmitterView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ uiView: ConfettiEmitterView, context: Context) {
        if trigger { uiView.burst() }
    }
}
#endif

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Haptics (Core Haptics + UIKit fallback)
// ─────────────────────────────────────────────────────────────────────────────

private final class CompletionHaptics {
    private var engine: CHHapticEngine?

    init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        try? engine?.start()
    }

    /// Short spark (transient) → 90 ms pause → rounded organic settle (continuous).
    /// Pattern source: Apple CHHapticEngine docs + "Short → pause → settle" from research.
    func play() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine else {
            fallback()
            return
        }

        let spark = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.70),
                CHHapticEventParameter(parameterID: .hapticSharpness,  value: 0.80),
            ],
            relativeTime: 0
        )
        let settle = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.40),
                CHHapticEventParameter(parameterID: .hapticSharpness,  value: 0.16), // low = round/organic
            ],
            relativeTime: 0.09,
            duration: 0.24
        )

        guard let pattern = try? CHHapticPattern(events: [spark, settle], parameters: []),
              let player  = try? engine.makePlayer(with: pattern) else {
            fallback()
            return
        }
        try? player.start(atTime: CHHapticTimeImmediate)
    }

    private func fallback() {
        #if canImport(UIKit)
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.success)
        #endif
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Count-up number
// ─────────────────────────────────────────────────────────────────────────────

private struct CountUpText: View {
    let target: Double
    let symbol: String

    @State private var displayed: Double = 0

    var body: some View {
        Text("\(symbol)\(String(format: "%.2f", displayed))")
            .font(.system(size: 64, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundColor(DS.label)
            .onAppear { startCountUp() }
    }

    private func startCountUp() {
        let reducedMotion: Bool = {
            #if canImport(UIKit)
            return UIAccessibility.isReduceMotionEnabled
            #else
            return false
            #endif
        }()

        // Duration: ~1.0 s for small amounts, up to 1.6 s for large — capped
        let duration: Double = reducedMotion ? 0.25 : min(1.0 + target / 80.0, 1.6)
        let fps: Double      = 30
        let totalSteps       = max(1, Int(duration * fps))
        var step             = 0

        // Ease-out via pow(1 - t, 2.5): fast start, precise landing
        Timer.scheduledTimer(withTimeInterval: 1.0 / fps, repeats: true) { timer in
            step += 1
            let t     = Double(step) / Double(totalSteps)
            let eased = 1.0 - pow(1.0 - t, 2.5)
            displayed = min(eased * target, target)
            if step >= totalSteps {
                displayed = target
                timer.invalidate()
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - CompletionView
// ─────────────────────────────────────────────────────────────────────────────

struct CompletionView: View {
    let result: CompletionResult
    let onNewJourney:  () -> Void
    let onViewHistory: () -> Void

    @State private var contentVisible = false
    @State private var statsVisible   = false
    @State private var confettiFired  = false

    private let haptics = CompletionHaptics()

    var body: some View {
        ZStack {
            DS.bg.ignoresSafeArea()

            #if canImport(UIKit)
            ConfettiOverlay(trigger: confettiFired)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            #endif

            VStack(spacing: 0) {
                Spacer()

                // ── Earnings + streak ─────────────────────────────────────
                VStack(spacing: 12) {
                    Text("SESSION COMPLETE")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(3.5)
                        .foregroundColor(DS.labelDim)

                    if contentVisible {
                        CountUpText(target: result.breakdown.finalPay, symbol: "€")
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }

                    // Streak badge
                    HStack(spacing: 6) {
                        Text("🔥").font(.system(size: 14))
                        Text("\(result.streakDays) day\(result.streakDays == 1 ? "" : "s") streak")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(DS.accent)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(DS.accentDim)
                    .clipShape(Capsule())

                    if result.breakdown.freemiumMultiplier < 1 {
                        HStack(spacing: 6) {
                            Image(systemName: "chart.line.downtrend.xyaxis")
                            Text("Diminishing reward applied today")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(red: 1.0, green: 0.62, blue: 0.2))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(DS.surface)
                        .clipShape(Capsule())
                    }
                }
                .opacity(contentVisible ? 1 : 0)
                .scaleEffect(contentVisible ? 1 : 0.88)
                .animation(.spring(response: 0.55, dampingFraction: 0.78), value: contentVisible)

                Spacer().frame(height: 44)

                // ── Stats card ────────────────────────────────────────────
                if statsVisible {
                    VStack(spacing: 0) {
                        statRow(icon: "clock.fill",
                                label: "DURATION",
                                value: formattedDuration(result.durationSec))
                        Divider().background(DS.separator)
                        statRow(icon: "location.fill",
                                label: "DISTANCE",
                                value: formattedDistance(result.distanceMeters))
                        Divider().background(DS.separator)
                        statRow(icon: "chart.line.uptrend.xyaxis",
                                label: "ETA BAND",
                                value: etaBandLabel(result.etaBand),
                                valueColor: etaBandColor(result.etaBand))
                    }
                    .glassCard(cornerRadius: 16)
                    .padding(.horizontal, 28)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Spacer().frame(height: 28)

                // ── Action buttons ────────────────────────────────────────
                if statsVisible {
                    VStack(spacing: 10) {
                        PremiumPrimaryButton(
                            title: "New Journey",
                            isLoading: false,
                            isDisabled: false,
                            action: onNewJourney
                        )
                        PremiumSecondaryButton(
                            title: "View History",
                            isDisabled: false,
                            action: onViewHistory
                        )
                    }
                    .padding(.horizontal, 28)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Spacer().frame(height: 52)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            choreograph()
            Analytics.screenViewed("Completion")
        }
    }

    // MARK: – Choreography (ms timeline per research)

    private func choreograph() {
        // 0 ms: haptic spark + settle
        haptics.play()

        // 120 ms: earnings number + streak badge
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            contentVisible = true
        }

        // 280 ms: confetti burst (peaks ~550 ms, resolves ~2.3 s)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            confettiFired = true
        }

        // 950 ms: stats + buttons slide up from bottom
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            withAnimation(.spring(response: 0.50, dampingFraction: 0.82)) {
                statsVisible = true
            }
        }
    }

    // MARK: – Helpers

    private func statRow(icon: String,
                         label: String,
                         value: String,
                         valueColor: Color = DS.label) -> some View {
        HStack {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundColor(DS.labelDim)
                .frame(width: 20)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(DS.labelDim)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundColor(valueColor)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func formattedDuration(_ sec: TimeInterval) -> String {
        let m = Int(sec) / 60
        let s = Int(sec) % 60
        return s == 0 ? "\(m) min" : "\(m)m \(s)s"
    }

    private func formattedDistance(_ m: Double) -> String {
        m >= 1_000 ? String(format: "%.1f km", m / 1_000) : "\(Int(m)) m"
    }

    private func etaBandLabel(_ b: ETABand) -> String {
        switch b {
        case .short:  return "UNDER TARGET"
        case .medium: return "ON TIME"
        case .long:   return "EXTENDED"
        }
    }

    private func etaBandColor(_ b: ETABand) -> Color {
        switch b {
        case .short:  return Color(red: 1.0, green: 0.62, blue: 0.2)
        case .medium: return DS.positive
        case .long:   return DS.accent
        }
    }
}

// MARK: – Preview

#Preview {
    CompletionView(
        result: CompletionResult(
            breakdown: RewardBreakdown(
                basePay: 9.5,
                longSessionMultiplier: 1.08,
                fatigueGuardMultiplier: 1.0,
                streakMultiplier: 1.045,
                freemiumMultiplier: 1.0,
                finalPay: 14
            ),
            streakDays: 3,
            distanceMeters: 8_400,
            durationSec: 1_800,
            etaBand: .medium
        ),
        onNewJourney: {},
        onViewHistory: {}
    )
}
