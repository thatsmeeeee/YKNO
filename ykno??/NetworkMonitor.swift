import Combine
import Foundation
import Network

/// Watches the device network path in real time using NWPathMonitor.
/// Inject as @EnvironmentObject and observe `isConnected`.
@MainActor
final class NetworkMonitor: ObservableObject {

    @Published private(set) var isConnected: Bool = true

    private let monitor = NWPathMonitor()
    private let queue   = DispatchQueue(label: "com.ykno.network", qos: .utility)

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            Task { @MainActor [weak self] in
                self?.isConnected = connected
            }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}
