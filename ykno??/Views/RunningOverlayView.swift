import CoreLocation
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

@MainActor
struct RunningOverlayView: View {
    @EnvironmentObject private var coordinator: SessionCoordinator
    @State private var showPauseMenu = false
    @State private var showStopConfirm = false

    let frame: PlaybackFrame

    init(frame: PlaybackFrame) {
        self.frame = frame
    }

    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack(alignment: .top) {
                if coordinator.isPaused {
                    DS.bg.opacity(0.72)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if showPauseMenu && !coordinator.isPaused {
                    DS.bg.opacity(0.28)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                showPauseMenu = false
                            }
                        }
                        .transition(.opacity)
                }

                if coordinator.isPaused {
                    VStack {
                        Spacer()
                        PausedCard()
                        Spacer()
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
                }

                if showPauseMenu && !coordinator.isPaused {
                    controlMenu(isLandscape: isLandscape, safeInsets: geometry.safeAreaInsets)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96)),
                            removal: .opacity
                        ))
                        .zIndex(2)
                }

                if isLandscape {
                    HStack(spacing: 0) {
                        Spacer()
                        landscapeHUD(frame: frame, safeInsets: geometry.safeAreaInsets)
                    }
                } else {
                    VStack(spacing: 0) {
                        Spacer()
                        bottomHUD(frame: frame, safeBottomInset: geometry.safeAreaInsets.bottom)
                    }
                }
            }
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.74), value: showPauseMenu)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: coordinator.isPaused)
        .onChange(of: coordinator.isPaused) { _, _ in showPauseMenu = false }
        .onChange(of: coordinator.state) { _, _ in showPauseMenu = false }
        .alert("Stop journey?", isPresented: $showStopConfirm) {
            Button("Keep Running", role: .cancel) {}
            Button("Stop Session", role: .destructive) {
                coordinator.stopSession(userInitiated: true)
            }
        } message: {
            Text("This will end your route now and the session won’t be recorded.")
        }
    }

    private func controlMenu(isLandscape: Bool, safeInsets: EdgeInsets) -> some View {
        Group {
            if isLandscape {
                HStack {
                    Spacer()
                    menuCard
                    .padding(.trailing, max(24, safeInsets.trailing + 24))
                    .padding(.bottom, max(32, safeInsets.bottom + 104))
                }
            } else {
                VStack(spacing: 0) {
                    Spacer()
                    menuCard
                    .padding(.bottom, 110)
                }
            }
        }
    }

    private var menuCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("SESSION CONTROLS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(2.4)
                    .foregroundColor(DS.labelDim)

                Text("Pause the journey or stop and return to menu.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.labelDim)
            }

            VStack(spacing: 8) {
                pauseButton
                stopButton
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(width: 244, alignment: .leading)
        .background(DS.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(DS.border2, lineWidth: 0.5)
        )
    }

    private var pauseButton: some View {
        Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) { showPauseMenu = false }
            coordinator.togglePause()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("Pause")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
            }
            .foregroundColor(DS.label)
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(DS.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(DS.border2, lineWidth: 0.5)
            )
        }
        .accessibilityLabel("Pause journey")
        .accessibilityHint("Pauses the active focus journey.")
    }

    private var stopButton: some View {
        Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) { showPauseMenu = false }
            showStopConfirm = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("Stop")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
            }
            .foregroundColor(DS.danger)
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(DS.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(DS.danger.opacity(0.32), lineWidth: 0.5)
            )
        }
        .accessibilityLabel("Stop journey")
        .accessibilityHint("Stops the active focus journey and returns to menu.")
    }

    private func bottomHUD(frame: PlaybackFrame, safeBottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [.clear, DS.bg.opacity(0.94)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 110)
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(DS.separator)
                        Rectangle()
                            .fill(coordinator.isPaused ? DS.accent.opacity(0.5) : DS.accent)
                            .frame(width: geo.size.width * frame.progress)
                            .animation(.linear(duration: 0.5), value: frame.progress)
                    }
                }
                .frame(height: 1)

                ZStack {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TIME LEFT")
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(1.5)
                                .foregroundColor(DS.labelDim)
                            Text(timeString(frame.remainingTime))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundColor(coordinator.isPaused ? DS.accent : DS.label)
                                .contentTransition(.numericText())
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text("REMAINING")
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(1.5)
                                .foregroundColor(DS.labelDim)
                            Text(formattedDistance(frame.remainingDistanceMeters))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundColor(DS.label)
                                .id(formattedDistance(frame.remainingDistanceMeters))
                                .transition(.asymmetric(
                                    insertion: .move(edge: .top).combined(with: .opacity),
                                    removal: .move(edge: .bottom).combined(with: .opacity)
                                ))
                        }
                    }

                    if coordinator.isPaused {
                        Text("PAUSED")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(3)
                            .foregroundColor(DS.accent)
                    } else {
                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.74)) {
                                showPauseMenu.toggle()
                            }
                        } label: {
                            Image(systemName: showPauseMenu ? "xmark" : "pause.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(DS.label)
                                .frame(width: 44, height: 44)
                                .background(DS.surface, in: Circle())
                                .overlay(Circle().strokeBorder(DS.border2, lineWidth: 0.5))
                                .scaleEffect(showPauseMenu ? 0.92 : 1.0)
                        }
                        .accessibilityLabel(showPauseMenu ? "Close controls" : "Open journey controls")
                        .accessibilityHint("Opens pause and stop actions for the current journey.")
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 14)
                .padding(.bottom, max(14, safeBottomInset > 0 ? 20 : 14))
            }
            .background {
                DS.bg.opacity(0.94).ignoresSafeArea(edges: .bottom)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func landscapeHUD(frame: PlaybackFrame, safeInsets: EdgeInsets) -> some View {
        VStack {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                progressBar(progress: frame.progress)

                landscapeStatBlock(
                    title: "TIME LEFT",
                    value: timeString(frame.remainingTime),
                    accent: coordinator.isPaused ? DS.accent : DS.label
                )

                landscapeStatBlock(
                    title: "REMAINING",
                    value: formattedDistance(frame.remainingDistanceMeters),
                    accent: DS.label
                )

                HStack {
                    if coordinator.isPaused {
                        Text("PAUSED")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(3)
                            .foregroundColor(DS.accent)
                    } else {
                        Text("SESSION RUNNING")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(2)
                            .foregroundColor(DS.labelDim)
                    }

                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.74)) {
                            showPauseMenu.toggle()
                        }
                    } label: {
                        Image(systemName: showPauseMenu ? "xmark" : "pause.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(DS.label)
                            .frame(width: 44, height: 44)
                            .background(DS.surface, in: Circle())
                            .overlay(Circle().strokeBorder(DS.border2, lineWidth: 0.5))
                            .scaleEffect(showPauseMenu ? 0.92 : 1.0)
                    }
                    .accessibilityLabel(showPauseMenu ? "Close controls" : "Open journey controls")
                    .accessibilityHint("Opens pause and stop actions for the current journey.")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, max(16, safeInsets.bottom + 10))
            .frame(width: 240)
            .background(DS.bg.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(DS.border, lineWidth: 0.5)
            )
            .padding(.trailing, max(16, safeInsets.trailing + 16))
            .padding(.bottom, max(12, safeInsets.bottom + 12))
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func progressBar(progress: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(DS.separator)
                Rectangle()
                    .fill(coordinator.isPaused ? DS.accent.opacity(0.5) : DS.accent)
                    .frame(width: geo.size.width * progress)
                    .animation(.linear(duration: 0.5), value: progress)
            }
        }
        .frame(height: 2)
    }

    private func landscapeStatBlock(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(DS.labelDim)
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundColor(accent)
                .contentTransition(.numericText())
        }
    }

    private func timeString(_ value: TimeInterval) -> String {
        let total = max(Int(value.rounded()), 0)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func formattedDistance(_ value: CLLocationDistance) -> String {
        value >= 1000 ? String(format: "%.1f km", value / 1000) : "\(Int(value)) m"
    }
}

#Preview {
    RunningOverlayView(
        frame: PlaybackFrame(
            coordinate: CLLocationCoordinate2D(latitude: 50.0755, longitude: 14.4378),
            heading: 0,
            progress: 0.42,
            remainingTime: 19 * 60,
            remainingDistanceMeters: 3_400
        )
    )
    .environmentObject(SessionCoordinator())
}
