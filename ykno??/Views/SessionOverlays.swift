import SwiftUI

@MainActor
struct PausedCard: View {
    @EnvironmentObject private var coordinator: SessionCoordinator
    @State private var showStopConfirm = false

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 42))
                    .foregroundColor(DS.accent)
                Text("PAUSED")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(4)
                    .foregroundColor(DS.accent)
            }

            VStack(spacing: 10) {
                Button { coordinator.togglePause() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Resume")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(DS.bg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(DS.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityLabel("Resume journey")
                .accessibilityHint("Resumes the paused focus journey.")

                Button { showStopConfirm = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Back to Menu")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(DS.danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(DS.danger.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(DS.danger.opacity(0.35), lineWidth: 0.5)
                    )
                }
                .accessibilityLabel("Back to menu")
                .accessibilityHint("Stops journey and returns to pre-start screen.")
            }
        }
        .padding(24)
        .glassCard(cornerRadius: 22)
        .padding(.horizontal, 32)
        .alert("Stop journey?", isPresented: $showStopConfirm) {
            Button("Keep Running", role: .cancel) {}
            Button("Stop Session", role: .destructive) {
                coordinator.stopSession(userInitiated: true)
            }
        } message: {
            Text("This will end your route now and the session won’t be recorded.")
        }
    }
}

@MainActor
struct LoadingOverlay: View {
    @EnvironmentObject private var coordinator: SessionCoordinator

    var body: some View {
        ZStack {
            DS.bg.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(DS.accent)
                    .scaleEffect(1.2)
                Text(coordinator.isOffersLoading ? "Finding routes…" : "Preparing journey…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.label)
            }
            .padding(28)
            .glassCard(cornerRadius: 20)
        }
    }
}

#Preview("PausedCard") {
    PausedCard()
        .environmentObject(SessionCoordinator())
}

#Preview("LoadingOverlay") {
    LoadingOverlay()
        .environmentObject(SessionCoordinator())
}