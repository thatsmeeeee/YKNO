import Combine
import CoreLocation
import SwiftUI

@MainActor
struct OnboardingView: View {
    let onFinish: () -> Void
    
    @Environment(\.openURL) private var openURL
    
    @StateObject private var locationRequester = LocationPermissionRequester()
    @State private var currentPage: Int = 0
    @State private var notificationsEnabled = false
    @State private var routeProgress: CGFloat = 0
    @State private var line1Visible = false
    @State private var line2Visible = false
    @State private var subtitleVisible = false
    @State private var glowPulse = false
    @State private var step1Visible = false
    @State private var step2Visible = false
    @State private var step3Visible = false
    @State private var pageTwoAnimationRun = 0
    @State private var heroCardVisible = false
    
    var body: some View {
        ZStack {
            DS.bg.ignoresSafeArea()
            
            VStack(spacing: 0) {
                TabView(selection: $currentPage) {
                    pageOne
                        .tag(0)
                    pageTwo
                        .tag(1)
                    pageThree
                        .tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                
                Button {
                    if currentPage < 2 {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            currentPage += 1
                        }
                    } else {
                        onFinish()
                    }
                } label: {
                    Text(currentPage < 2 ? "Next" : "Get Started")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(DS.bg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(DS.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .onChange(of: currentPage) { _, newPage in
                if newPage == 1 {
                    animatePageTwoSteps()
                } else {
                    resetPageTwoSteps()
                }
            }
            .preferredColorScheme(.dark)
        }
    }
        
    private var pageOne: some View {
            VStack(spacing: 0) {
                Spacer()
                
                VStack(spacing: 10) {
                    Text("Get things done.")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(DS.label)
                        .offset(y: line1Visible ? 0 : 20)
                        .opacity(line1Visible ? 1 : 0)
                    
                    Text("On the road.")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(DS.accent)
                        .offset(y: line2Visible ? 0 : 20)
                        .opacity(line2Visible ? 1 : 0)
                    
                    Text("Your focus session. Moving forward.")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(DS.labelDim)
                        .padding(.top, 10)
                        .offset(y: subtitleVisible ? 0 : 20)
                        .opacity(subtitleVisible ? 1 : 0)
                }
                .multilineTextAlignment(.center)
                
                Spacer().frame(height: 44)
                
                routePreviewCard
                
                Spacer()
            }
            .padding(.top, 24)
            .onAppear {
                guard !line1Visible else { return }

                routeProgress = 0
                
                withAnimation(.easeOut(duration: 0.5).delay(0.2)) { line1Visible = true }
                withAnimation(.easeOut(duration: 0.5).delay(0.45)) { line2Visible = true }
                withAnimation(.easeOut(duration: 0.5).delay(0.7)) { subtitleVisible = true }
                withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true)) {
                    glowPulse = true
                }
                withAnimation(.spring(response: 0.72, dampingFraction: 0.88).delay(0.12)) {
                    heroCardVisible = true
                }

                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(420))
                    withAnimation(.easeInOut(duration: 2.5)) {
                        routeProgress = 1.0
                    }
                }
            }
        }
        
        private var routePreviewCard: some View {
            RoutePreviewCard(routeProgress: routeProgress, glowPulse: glowPulse)
                .padding(.horizontal, 32)
                .scaleEffect(heroCardVisible ? 1 : 0.97)
                .offset(y: heroCardVisible ? 0 : 22)
                .opacity(heroCardVisible ? 1 : 0)
                .animation(.spring(response: 0.7, dampingFraction: 0.88), value: heroCardVisible)
        }
        
        private var pageTwo: some View {
            VStack(alignment: .leading, spacing: 0) {
                Spacer()
                
                Text("Three steps.")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(DS.label)
                
                Text("That's all it takes.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(DS.labelDim)
                    .padding(.top, 4)
                
                VStack(alignment: .leading, spacing: 0) {
                    timelineStep(
                        number: "1",
                        label: "Set your time",
                        description: "Pick how long you want to focus.",
                        isVisible: step1Visible
                    )
                    timelineConnector
                        .opacity(step2Visible ? 1 : 0)
                        .animation(.easeOut(duration: 0.9), value: step2Visible)
                    timelineStep(
                        number: "2",
                        label: "Pick a route",
                        description: "YKNO finds real routes around you. Choose one and go.",
                        isVisible: step2Visible
                    )
                    timelineConnector
                        .opacity(step3Visible ? 1 : 0)
                        .animation(.easeOut(duration: 0.9), value: step3Visible)
                    timelineStep(
                        number: "3",
                        label: "Arrive. Earn.",
                        description: "Watch the map move. Complete the journey, collect your reward.",
                        isVisible: step3Visible
                    )
                }
                .padding(.top, 26)
                
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 16)
        }
        
        private var pageThree: some View {
            VStack(alignment: .leading, spacing: 0) {
                Spacer()
                
                Text("Before we go")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(DS.label)
                
                Text("YKNO uses your location to find routes nearby. We only check it when you search — never in the background.")
                    .font(.system(size: 14))
                    .foregroundColor(DS.labelDim)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 8)
                
                VStack(spacing: 14) {
                    Button {
                        switch locationRequester.authorizationStatus {
                        case .authorizedAlways, .authorizedWhenInUse:
                            break
                        case .denied, .restricted:
                            if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                openURL(settingsURL)
                            }
                        case .notDetermined:
                            locationRequester.requestWhenInUseAuthorization()
                        @unknown default:
                            locationRequester.requestWhenInUseAuthorization()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if isLocationEnabled {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(DS.positive)
                                Text("Location enabled")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(DS.positive)
                            } else {
                                Image(systemName: locationButtonTitle == "Open Settings" ? "gearshape.fill" : "location.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(DS.bg)
                                Text(locationButtonTitle)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(DS.bg)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(isLocationEnabled ? DS.surface : DS.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    
                    VStack(spacing: 8) {
                        Button {
                            Task {
                                notificationsEnabled = await NotificationService.shared.requestAuthorization()
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: notificationsEnabled ? "checkmark.circle.fill" : "bell.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(notificationsEnabled ? DS.positive : DS.label)
                                
                                Text(notificationsEnabled ? "Reminders enabled" : "Enable reminders")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(notificationsEnabled ? DS.positive : DS.label)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(DS.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        
                        Text("We'll nudge you when your streak is at risk. Rare and useful.")
                            .font(.system(size: 12))
                            .foregroundColor(DS.labelDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    
                    Button {
                        onFinish()
                    } label: {
                        Text("Skip for now — I'll set up later")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(DS.labelDim)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                }
                .padding(.top, 28)
                
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 16)
        }
        
        private var locationButtonTitle: String {
            switch locationRequester.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse:
                return "Location enabled"
            case .denied, .restricted:
                return "Open Settings"
            case .notDetermined:
                return "Enable Location"
            @unknown default:
                return "Enable Location"
            }
        }
        
        private var isLocationEnabled: Bool {
            switch locationRequester.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse:
                return true
            default:
                return false
            }
        }
        
        private var timelineConnector: some View {
            Rectangle()
                .fill(DS.separator)
                .frame(width: 1, height: 20)
                .padding(.leading, 17)
                .padding(.vertical, 8)
        }
        
        private func timelineStep(number: String, label: String, description: String, isVisible: Bool) -> some View {
            HStack(alignment: .top, spacing: 12) {
                Text(number)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(DS.accent)
                    .frame(width: 34, height: 34)
                    .background(DS.accentDim)
                    .clipShape(Circle())
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(label)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(DS.label)
                    
                    Text(description)
                        .font(.system(size: 14))
                        .foregroundColor(DS.labelDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
            .offset(y: isVisible ? 0 : 18)
            .opacity(isVisible ? 1 : 0)
            .animation(.easeOut(duration: 0.9), value: isVisible)
        }
        
        private func resetPageTwoSteps() {
            pageTwoAnimationRun += 1
            step1Visible = false
            step2Visible = false
            step3Visible = false
        }
        
        private func animatePageTwoSteps() {
            resetPageTwoSteps()
            let run = pageTwoAnimationRun
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                guard run == pageTwoAnimationRun else { return }
                step1Visible = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) {
                guard run == pageTwoAnimationRun else { return }
                step2Visible = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.96) {
                guard run == pageTwoAnimationRun else { return }
                step3Visible = true
            }
        }
    }
    
    @MainActor
    private final class LocationPermissionRequester: NSObject, ObservableObject, CLLocationManagerDelegate {
        @Published private(set) var authorizationStatus: CLAuthorizationStatus
        
        private let manager = CLLocationManager()
        
        override init() {
            authorizationStatus = manager.authorizationStatus
            super.init()
            manager.delegate = self
        }
        
        func requestWhenInUseAuthorization() {
            if authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()
            }
        }
        
        func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            authorizationStatus = manager.authorizationStatus
        }
    }
    private struct RoutePreviewCard: View {
        let routeProgress: CGFloat
        let glowPulse: Bool
        
        var body: some View {
            let cardBackground = LinearGradient(
                colors: [DS.surface, DS.bg, DS.accentDim],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            let baseStroke = StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)
            
            return RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(DS.accent.opacity(0.45), lineWidth: 0.5)
                )
                .frame(height: 220)
                .overlay {
                    GeometryReader { geo in
                        ZStack {
                            GridOverlay()
                            
                            BackgroundPaths()
                                .stroke(DS.labelDim.opacity(0.10), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                            
                            RouteDots(geo: geo)
                            
                            MainRoutePath()
                                .stroke(DS.labelDim.opacity(0.18), style: baseStroke)
                            
                            MainRoutePath()
                                .trim(from: 0, to: routeProgress)
                                .stroke(
                                    LinearGradient(
                                        colors: [DS.accentDim, DS.accent],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    style: baseStroke
                                )
                            
                            // Destination pulse and dot
                            Circle()
                                .fill(DS.accent.opacity(glowPulse ? 0.35 : 0.18))
                                .frame(width: glowPulse ? 28 : 20, height: glowPulse ? 28 : 20)
                                .position(x: geo.size.width * 0.88, y: geo.size.height * 0.20)
                            
                            Circle()
                                .fill(DS.accent)
                                .frame(width: 10, height: 10)
                                .position(x: geo.size.width * 0.88, y: geo.size.height * 0.20)
                            
                            RouteCarBadge(progress: routeProgress, size: geo.size)
                            
                            // Status chip
                            VStack {
                                Spacer()
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(DS.positive)
                                        .frame(width: 7, height: 7)
                                    
                                    Text("Journey in progress")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(DS.labelDim)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(DS.surface.opacity(0.9), in: Capsule())
                            }
                            .padding(.bottom, 16)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
        }
    }
    
    private struct RouteCarBadge: View {
        let progress: CGFloat
        let size: CGSize
        
        private var routePoints: [CGPoint] {
            [
                CGPoint(x: 0.14, y: 0.76),
                CGPoint(x: 0.48, y: 0.56),
                CGPoint(x: 0.78, y: 0.34),
                CGPoint(x: 0.88, y: 0.20)
            ]
        }
        
        private var currentPoint: CGPoint {
            let clamped = min(max(progress, 0), 1)
            let scaled = clamped * CGFloat(routePoints.count - 1)
            let index = min(Int(scaled), routePoints.count - 2)
            let localProgress = scaled - CGFloat(index)
            let start = routePoints[index]
            let end = routePoints[index + 1]
            
            return CGPoint(
                x: ((start.x + ((end.x - start.x) * localProgress)) * size.width),
                y: ((start.y + ((end.y - start.y) * localProgress)) * size.height)
            )
        }
        
        var body: some View {
            Image(systemName: "car.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(DS.bg)
                .frame(width: 28, height: 28)
                .background(DS.accent, in: Circle())
                .position(currentPoint)
        }
    }
    
    private struct GridOverlay: View {
        var body: some View {
            ZStack {
                VStack(spacing: 22) {
                    ForEach(0..<5, id: \.self) { _ in
                        Rectangle()
                            .fill(DS.separator.opacity(0.35))
                            .frame(height: 1)
                    }
                }
                .padding(.horizontal, 18)
                
                HStack(spacing: 28) {
                    ForEach(0..<4, id: \.self) { _ in
                        Rectangle()
                            .fill(DS.separator.opacity(0.2))
                            .frame(width: 1)
                    }
                }
                .padding(.vertical, 18)
            }
        }
    }
    
    private struct BackgroundPaths: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            // Path 1
            p.move(to: CGPoint(x: rect.width * 0.06, y: rect.height * 0.30))
            p.addCurve(to: CGPoint(x: rect.width * 0.38, y: rect.height * 0.18),
                       control1: CGPoint(x: rect.width * 0.14, y: rect.height * 0.16),
                       control2: CGPoint(x: rect.width * 0.27, y: rect.height * 0.34))
            p.addCurve(to: CGPoint(x: rect.width * 0.72, y: rect.height * 0.26),
                       control1: CGPoint(x: rect.width * 0.48, y: rect.height * 0.08),
                       control2: CGPoint(x: rect.width * 0.58, y: rect.height * 0.34))
            p.addCurve(to: CGPoint(x: rect.width * 0.95, y: rect.height * 0.14),
                       control1: CGPoint(x: rect.width * 0.82, y: rect.height * 0.20),
                       control2: CGPoint(x: rect.width * 0.88, y: rect.height * 0.06))
            
            // Path 2
            p.move(to: CGPoint(x: rect.width * 0.08, y: rect.height * 0.90))
            p.addCurve(to: CGPoint(x: rect.width * 0.32, y: rect.height * 0.72),
                       control1: CGPoint(x: rect.width * 0.16, y: rect.height * 0.78),
                       control2: CGPoint(x: rect.width * 0.22, y: rect.height * 0.92))
            p.addCurve(to: CGPoint(x: rect.width * 0.64, y: rect.height * 0.78),
                       control1: CGPoint(x: rect.width * 0.40, y: rect.height * 0.58),
                       control2: CGPoint(x: rect.width * 0.53, y: rect.height * 0.92))
            p.addCurve(to: CGPoint(x: rect.width * 0.90, y: rect.height * 0.64),
                       control1: CGPoint(x: rect.width * 0.74, y: rect.height * 0.66),
                       control2: CGPoint(x: rect.width * 0.84, y: rect.height * 0.78))
            
            // Path 3
            p.move(to: CGPoint(x: rect.width * 0.22, y: rect.height * 0.06))
            p.addCurve(to: CGPoint(x: rect.width * 0.16, y: rect.height * 0.94),
                       control1: CGPoint(x: rect.width * 0.30, y: rect.height * 0.28),
                       control2: CGPoint(x: rect.width * 0.08, y: rect.height * 0.58))
            
            // Path 4
            p.move(to: CGPoint(x: rect.width * 0.70, y: rect.height * 0.02))
            p.addCurve(to: CGPoint(x: rect.width * 0.58, y: rect.height * 0.96),
                       control1: CGPoint(x: rect.width * 0.82, y: rect.height * 0.26),
                       control2: CGPoint(x: rect.width * 0.48, y: rect.height * 0.58))
            
            return p
        }
    }
    
    private struct MainRoutePath: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.width * 0.14, y: rect.height * 0.76))
            path.addCurve(
                to: CGPoint(x: rect.width * 0.48, y: rect.height * 0.56),
                control1: CGPoint(x: rect.width * 0.22, y: rect.height * 0.66),
                control2: CGPoint(x: rect.width * 0.34, y: rect.height * 0.64)
            )
            path.addCurve(
                to: CGPoint(x: rect.width * 0.78, y: rect.height * 0.34),
                control1: CGPoint(x: rect.width * 0.61, y: rect.height * 0.44),
                control2: CGPoint(x: rect.width * 0.69, y: rect.height * 0.39)
            )
            path.addCurve(
                to: CGPoint(x: rect.width * 0.88, y: rect.height * 0.20),
                control1: CGPoint(x: rect.width * 0.82, y: rect.height * 0.29),
                control2: CGPoint(x: rect.width * 0.86, y: rect.height * 0.25)
            )
            return path
        }
    }
    
    private struct RouteDots: View {
        let geo: GeometryProxy
        
        var body: some View {
            ForEach([CGPoint(x: 0.38, y: 0.18), CGPoint(x: 0.72, y: 0.26), CGPoint(x: 0.32, y: 0.72), CGPoint(x: 0.64, y: 0.78)], id: \.x) { point in
                Circle()
                    .fill(DS.surface.opacity(0.95))
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(DS.labelDim.opacity(0.15), lineWidth: 0.5))
                    .position(x: geo.size.width * point.x, y: geo.size.height * point.y)
            }
        }
    }

