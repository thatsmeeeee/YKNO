import CoreLocation
import MapKit
import SwiftUI

#if canImport(UIKit)
import UIKit

struct MapSceneView: UIViewRepresentable {
    var routeCoordinates: [CLLocationCoordinate2D]
    var previewRouteCoordinates: [CLLocationCoordinate2D]
    var playbackFrame: PlaybackFrame?
    var suggestedCoordinates: [CLLocationCoordinate2D]
    var initialCoordinate: CLLocationCoordinate2D?
    var cameraTransitionToken: UUID
    var resetToken: UUID
    var previewBottomInset: CGFloat = 380

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.mapType = .mutedStandard
        mapView.showsCompass = false
        mapView.showsScale = false
        mapView.showsUserLocation = true
        mapView.isAccessibilityElement = true
        mapView.accessibilityLabel = "Journey map"
        mapView.accessibilityHint = "Shows your route, destination suggestions, and live journey progress."
        mapView.delegate = context.coordinator
        context.coordinator.attach(to: mapView)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        if playbackFrame != nil {
            mapView.accessibilityValue = "Active journey in progress"
        } else if !previewRouteCoordinates.isEmpty {
            mapView.accessibilityValue = "Preview route available"
        } else {
            mapView.accessibilityValue = "Map ready"
        }

        if context.coordinator.resetToken != resetToken {
            context.coordinator.resetToken = resetToken
            context.coordinator.reset()
        }

        let hasActiveRoute = context.coordinator.updateActiveRoute(routeCoordinates)
        if !hasActiveRoute {
            context.coordinator.updatePreviewRoute(previewRouteCoordinates, bottomInset: previewBottomInset)
        } else {
            context.coordinator.clearPreviewRoute()
        }
        context.coordinator.updateSuggestions(suggestedCoordinates)
        context.coordinator.updateInitialCamera(initialCoordinate)

        if let frame = playbackFrame {
            context.coordinator.updatePlayback(frame)
            context.coordinator.transitionToNavigationIfNeeded(token: cameraTransitionToken, frame: frame)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        private enum OverlayMode {
            case active
            case preview
        }

        private weak var mapView: MKMapView?
        private var routeOverlay: MKPolyline?
        private var overlayMode: OverlayMode?
        private let carAnnotation = CarAnnotation()
        private var suggestionAnnotations: [SuggestionAnnotation] = []
        private let cameraController = MapCameraController()
        private var lastInitialCoordinate: CLLocationCoordinate2D?
        private var hasAppliedInitialCamera = false
        private var lastCameraTransitionToken = UUID()
        private var lastPreviewBottomInset: CGFloat = 0
        private var smoothedCarHeading: CLLocationDirection?
        private var lastCarCoordinate: CLLocationCoordinate2D?

        var resetToken = UUID()

        func attach(to mapView: MKMapView) {
            self.mapView = mapView
            mapView.addAnnotation(carAnnotation)
        }

        func reset() {
            guard let mapView else { return }
            if let routeOverlay {
                mapView.removeOverlay(routeOverlay)
                self.routeOverlay = nil
            }
            overlayMode = nil
            if !suggestionAnnotations.isEmpty {
                mapView.removeAnnotations(suggestionAnnotations)
                suggestionAnnotations.removeAll()
            }
            cameraController.reset()
            hasAppliedInitialCamera = false
            lastInitialCoordinate = nil
            lastCameraTransitionToken = UUID()
            lastPreviewBottomInset = 0
        }

        func updateInitialCamera(_ coordinate: CLLocationCoordinate2D?) {
            guard let mapView, let coordinate, CLLocationCoordinate2DIsValid(coordinate) else { return }
            guard routeOverlay == nil else { return }

            if hasAppliedInitialCamera,
               let lastInitialCoordinate,
               lastInitialCoordinate.isApproximatelyEqual(to: coordinate) {
                return
            }

            let region = MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
            )
            mapView.setRegion(region, animated: false)
            lastInitialCoordinate = coordinate
            hasAppliedInitialCamera = true
        }

        func updateSuggestions(_ coordinates: [CLLocationCoordinate2D]) {
            guard let mapView else { return }
            let valid = coordinates.filter { CLLocationCoordinate2DIsValid($0) }
            let current = suggestionAnnotations.map(\.coordinate)
            if current.count == valid.count,
               zip(current, valid).allSatisfy({ $0.isApproximatelyEqual(to: $1) }) {
                return
            }

            if !suggestionAnnotations.isEmpty {
                mapView.removeAnnotations(suggestionAnnotations)
                suggestionAnnotations.removeAll()
            }

            suggestionAnnotations = valid.map { coordinate in
                let annotation = SuggestionAnnotation()
                annotation.coordinate = coordinate
                return annotation
            }
            mapView.addAnnotations(suggestionAnnotations)
        }

        @discardableResult
        func updateActiveRoute(_ coordinates: [CLLocationCoordinate2D]) -> Bool {
            guard let mapView else { return false }
            guard coordinates.count > 1 else {
                if overlayMode == .active, let routeOverlay {
                    mapView.removeOverlay(routeOverlay)
                    self.routeOverlay = nil
                    overlayMode = nil
                }
                return false
            }
            let shouldReplace =
                overlayMode != .active ||
                routeOverlay?.pointCount != coordinates.count ||
                routeOverlay?.coordinates.first?.isApproximatelyEqual(to: coordinates[0]) != true ||
                routeOverlay?.coordinates.last?.isApproximatelyEqual(to: coordinates[coordinates.count - 1]) != true
            guard shouldReplace else { return true }

            if let routeOverlay {
                mapView.removeOverlay(routeOverlay)
            }
            let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
            routeOverlay = polyline
            overlayMode = .active
            mapView.addOverlay(polyline)

            mapView.setVisibleMapRect(
                polyline.boundingMapRect,
                edgePadding: UIEdgeInsets(top: 90, left: 24, bottom: 200, right: 24),
                animated: false
            )
            return true
        }

        func updatePreviewRoute(_ coordinates: [CLLocationCoordinate2D], bottomInset: CGFloat) {
            guard let mapView, coordinates.count > 1 else {
                if overlayMode == .preview, let routeOverlay {
                    mapView?.removeOverlay(routeOverlay)
                    self.routeOverlay = nil
                    overlayMode = nil
                }
                return
            }

            let insetChanged = abs(bottomInset - lastPreviewBottomInset) > 10
            lastPreviewBottomInset = bottomInset

            let shouldReplace =
                overlayMode != .preview ||
                routeOverlay?.pointCount != coordinates.count ||
                routeOverlay?.coordinates.first?.isApproximatelyEqual(to: coordinates[0]) != true ||
                routeOverlay?.coordinates.last?.isApproximatelyEqual(to: coordinates[coordinates.count - 1]) != true
            guard shouldReplace || insetChanged else { return }

            if shouldReplace {
                if let routeOverlay { mapView.removeOverlay(routeOverlay) }
                let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
                routeOverlay = polyline
                overlayMode = .preview
                mapView.addOverlay(polyline)
            }

            guard let polyline = routeOverlay else { return }
            let safeBottom = mapView.safeAreaInsets.bottom
            mapView.setVisibleMapRect(
                polyline.boundingMapRect,
                edgePadding: UIEdgeInsets(top: 60, left: 40, bottom: bottomInset + safeBottom + 16, right: 40),
                animated: true
            )
        }

        func clearPreviewRoute() {
            guard let mapView else { return }
            if overlayMode == .preview, let routeOverlay {
                mapView.removeOverlay(routeOverlay)
                self.routeOverlay = nil
                overlayMode = nil
            }
        }

        func updatePlayback(_ frame: PlaybackFrame) {
            guard let mapView else { return }
            let movedEnough = hasMovedEnough(from: lastCarCoordinate, to: frame.coordinate)
            lastCarCoordinate = frame.coordinate

            carAnnotation.coordinate = frame.coordinate
            let stabilizedHeading = stabilizedCarHeading(frame.heading, movedEnough: movedEnough, progress: frame.progress)
            carAnnotation.heading = stabilizedHeading
            
            // Trigger view refresh with updated heading
            if let carView = mapView.view(for: carAnnotation) {
                updateCarView(carView, heading: stabilizedHeading)
            }
            
            cameraController.updateCamera(for: mapView, frame: frame, animated: false)
        }
        
        private func updateCarView(_ view: MKAnnotationView, heading: CLLocationDirection) {
            let radians = CGFloat(heading * .pi / 180.0)
            UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                view.transform = CGAffineTransform(rotationAngle: radians)
            }
        }

        private func stabilizedCarHeading(_ newHeading: CLLocationDirection, movedEnough: Bool, progress: Double) -> CLLocationDirection {
            guard newHeading.isFinite else { return smoothedCarHeading ?? 0 }

            // Lock heading near start or when not moving to prevent jitter
            if progress < 0.02 || !movedEnough {
                if smoothedCarHeading == nil {
                    smoothedCarHeading = 0
                }
                return smoothedCarHeading ?? 0
            }

            guard let current = smoothedCarHeading else {
                smoothedCarHeading = newHeading
                return newHeading
            }

            var delta = newHeading - current
            if delta > 180 { delta -= 360 }
            if delta < -180 { delta += 360 }

            // Ignore tiny jitter
            if abs(delta) < 2 {
                return current
            }

            let alpha = 0.18
            let next = fmod(current + delta * alpha + 360, 360)
            smoothedCarHeading = next
            return next
        }

        private func hasMovedEnough(from: CLLocationCoordinate2D?, to: CLLocationCoordinate2D) -> Bool {
            guard let from else { return true }
            let a = CLLocation(latitude: from.latitude, longitude: from.longitude)
            let b = CLLocation(latitude: to.latitude, longitude: to.longitude)
            return a.distance(from: b) > 0.8
        }

        func transitionToNavigationIfNeeded(token: UUID, frame: PlaybackFrame) {
            guard let mapView else { return }
            guard token != lastCameraTransitionToken else { return }
            lastCameraTransitionToken = token

            if let routeOverlay {
                mapView.setVisibleMapRect(
                    routeOverlay.boundingMapRect,
                    edgePadding: UIEdgeInsets(top: 80, left: 24, bottom: 180, right: 24),
                    animated: true
                )
            }
            cameraController.transitionToNavigation(for: mapView, frame: frame, duration: 1.0)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = UIColor.systemBlue.withAlphaComponent(0.9)
                renderer.lineWidth = 6
                renderer.lineCap = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let carAnnotation = annotation as? CarAnnotation {
                let identifier = "car-annotation"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) ?? MKAnnotationView(annotation: annotation, reuseIdentifier: identifier)
                view.annotation = annotation
                
                // 3D-style car with shadow
                let config = UIImage.SymbolConfiguration(pointSize: 22, weight: .bold)
                view.image = UIImage(systemName: "car.fill")?.applyingSymbolConfiguration(config)
                view.tintColor = UIColor(red: 0.22, green: 0.72, blue: 0.96, alpha: 1.0) // DS.accent
                view.centerOffset = CGPoint(x: 0, y: -10)
                view.layer.shadowColor = UIColor.black.cgColor
                view.layer.shadowOffset = CGSize(width: 0, height: 2)
                view.layer.shadowRadius = 4
                view.layer.shadowOpacity = 0.35
                
                // Apply current heading rotation
                updateCarView(view, heading: carAnnotation.heading)
                
                return view
            }
            if annotation is SuggestionAnnotation {
                let identifier = "suggestion-annotation"
                let marker = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
                marker.annotation = annotation
                marker.markerTintColor = UIColor.systemOrange
                marker.glyphImage = UIImage(systemName: "mappin")
                return marker
            }
            return nil
        }
    }
}

final class CarAnnotation: NSObject, MKAnnotation {
    dynamic var coordinate: CLLocationCoordinate2D = .init(latitude: 0, longitude: 0)
    var heading: CLLocationDirection = 0
}

final class SuggestionAnnotation: NSObject, MKAnnotation {
    dynamic var coordinate: CLLocationCoordinate2D = .init(latitude: 0, longitude: 0)
}

private extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var points = Array(repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&points, range: NSRange(location: 0, length: pointCount))
        return points
    }
}

private extension CLLocationCoordinate2D {
    func isApproximatelyEqual(to other: CLLocationCoordinate2D) -> Bool {
        abs(latitude - other.latitude) < 0.000_001 && abs(longitude - other.longitude) < 0.000_001
    }
}

// MARK: - Camera Controller

final class MapCameraController {
    private var smoothedHeading: CLLocationDirection?
    private let lowPassAlpha: Double = CameraTuning.lowPassAlpha
    private var transitionWorkItem: DispatchWorkItem?

    func reset() {
        transitionWorkItem?.cancel()
        transitionWorkItem = nil
        smoothedHeading = nil
    }

    // Shifts a coordinate ~`meters` ahead in the given compass heading.
    // With a pitched/tilted camera this offsets the viewport so the car
    // sits in the lower quarter of the visible area.
    private func lookAheadCoordinate(
        from coord: CLLocationCoordinate2D,
        heading: CLLocationDirection,
        meters: Double
    ) -> CLLocationCoordinate2D {
        let R = 6_371_000.0
        let lat  = coord.latitude  * .pi / 180
        let lon  = coord.longitude * .pi / 180
        let bear = heading * .pi / 180
        let d    = meters / R
        let lat2 = asin(sin(lat) * cos(d) + cos(lat) * sin(d) * cos(bear))
        let lon2 = lon + atan2(sin(bear) * sin(d) * cos(lat),
                               cos(d) - sin(lat) * sin(lat2))
        return CLLocationCoordinate2D(
            latitude:  lat2 * 180 / .pi,
            longitude: lon2 * 180 / .pi
        )
    }

    func updateCamera(for mapView: MKMapView, frame: PlaybackFrame, animated: Bool) {
        let heading = smoothedHeadingValue(frame.heading)
        let center  = lookAheadCoordinate(from: frame.coordinate, heading: heading, meters: 130)
        let camera = MKMapCamera(
            lookingAtCenter: center,
            fromDistance: CameraTuning.followDistance,
            pitch: CameraTuning.followPitch,
            heading: heading
        )
        mapView.setCamera(camera, animated: animated)
    }

    func transitionToNavigation(for mapView: MKMapView, frame: PlaybackFrame, duration: TimeInterval = 1.0) {
        transitionWorkItem?.cancel()
        let heading = smoothedHeadingValue(frame.heading)
        let center  = lookAheadCoordinate(from: frame.coordinate, heading: heading, meters: 130)
        let destinationCamera = MKMapCamera(
            lookingAtCenter: center,
            fromDistance: CameraTuning.followDistance,
            pitch: CameraTuning.followPitch,
            heading: heading
        )
        let workItem = DispatchWorkItem { [weak mapView] in
            guard let mapView else { return }
            mapView.setCamera(destinationCamera, animated: true)
        }
        transitionWorkItem = workItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(0, duration * CameraTuning.transitionDelayFactor),
            execute: workItem
        )
    }

    private func smoothedHeadingValue(_ newHeading: CLLocationDirection) -> CLLocationDirection {
        guard let current = smoothedHeading else {
            smoothedHeading = newHeading
            return newHeading
        }
        var delta = newHeading - current
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        let next = fmod(current + delta * lowPassAlpha + 360, 360)
        smoothedHeading = next
        return next
    }
}

#else

struct MapSceneView: View {
    var routeCoordinates: [CLLocationCoordinate2D]
    var previewRouteCoordinates: [CLLocationCoordinate2D]
    var playbackFrame: PlaybackFrame?
    var suggestedCoordinates: [CLLocationCoordinate2D]
    var initialCoordinate: CLLocationCoordinate2D?
    var cameraTransitionToken: UUID
    var resetToken: UUID

    var body: some View {
        Rectangle()
            .fill(Color.black.opacity(0.08))
            .overlay(Text("Map unavailable on this platform").font(.footnote).foregroundStyle(.secondary))
    }
}

#endif
