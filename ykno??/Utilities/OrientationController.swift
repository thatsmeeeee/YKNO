import SwiftUI

#if canImport(UIKit)
import UIKit

@MainActor
final class OrientationController {
    static let shared = OrientationController()

    private(set) var currentMask: UIInterfaceOrientationMask = .portrait

    private init() {}

    func update(allowsLandscape: Bool) {
        let nextMask: UIInterfaceOrientationMask = allowsLandscape ? .allButUpsideDown : .portrait
        guard currentMask != nextMask else { return }
        currentMask = nextMask

        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }

        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: nextMask)
        windowScene.requestGeometryUpdate(preferences) { error in
            assertionFailure("Orientation update failed: \(error.localizedDescription)")
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationController.shared.currentMask
    }
}
#endif
