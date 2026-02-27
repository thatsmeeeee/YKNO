import SwiftUI

// MARK: - PaywallSheet
//
// Minimal, clean paywall presented as a sheet.
// No guilt, no aggressive copy. Comfort/performance layer tone.

struct PaywallSheet: View {
    let copy: PaywallCopy.Variant
    let onDismiss: () -> Void
    let onUpgrade: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Handle area — dismiss on tap
            HStack {
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(DS.labelDim)
                        .frame(width: 32, height: 32)
                        .background(DS.surface)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Spacer().frame(height: 28)

            // Headline
            Text(copy.headline)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(DS.label)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Spacer().frame(height: 14)

            // Body
            Text(copy.body)
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(DS.labelDim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Spacer().frame(height: 12)

            // Feature highlights
            VStack(alignment: .leading, spacing: 10) {
                featureRow(icon: "clock.fill", text: "Sessions up to 90 minutes")
                featureRow(icon: "star.fill", text: "Full rewards, no limits")
                featureRow(icon: "map.fill", text: "12 cities to explore")
                featureRow(icon: "chart.bar.fill", text: "Performance insights")
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 18)

            Spacer()

            // CTA
            Button(action: onUpgrade) {
                Text(copy.cta)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(DS.bg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(DS.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.horizontal, 28)

            // Subtle dismiss text
            Button(action: onDismiss) {
                Text("Maybe later")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.labelDim)
            }
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(DS.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func featureRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundColor(DS.accent)
                .frame(width: 20)
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(DS.label)
        }
    }
}

// MARK: - Preview

#Preview {
    PaywallSheet(
        copy: PaywallCopy.variants[0],
        onDismiss: {},
        onUpgrade: {}
    )
}
