import CryptoKit
import Foundation
import Network

@MainActor
public final class NearbyBrowser {
    public enum State { case ready, waiting, failed }
    private let service: NearbyService
    private var current: NWBrowser?

    public init(service: NearbyService) {
        self.service = service
    }

    public func start(stateChanged: @escaping @MainActor (State) -> Void,
                      roomsChanged: @escaping @MainActor ([NearbyService.Advertisement]) -> Void) {
        guard current == nil else { return }
        let search = NWBrowser(for: .bonjourWithTXTRecord(type: service.type, domain: nil),
                               using: NearbyService.parameters())
        current = search
        search.stateUpdateHandler = { [weak self, weak search] state in
            Task { @MainActor [weak self] in
                guard let self, let search, current === search else { return }
                switch state {
                case .ready: stateChanged(.ready)
                case .waiting: stateChanged(.waiting)
                case .failed:
                    cancel()
                    stateChanged(.failed)
                default: break
                }
            }
        }
        search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
            Task { @MainActor [weak self] in
                guard let self, let search, current === search else { return }
                roomsChanged(results.compactMap { result in
                    guard case .bonjour(let txt) = result.metadata else { return nil }
                    return service.advertisement(from: txt, endpoint: result.endpoint)
                })
            }
        }
        search.start(queue: .main)
    }

    public func cancel() {
        let previous = current
        current = nil
        previous?.cancel()
    }
}

@MainActor
public final class NearbyListener {
    /// A socket can be bound before Bonjour has published the room.
    public enum State { case ready, advertised, waiting, failed }
    private var current: NWListener?
    var makeListener: (NWParameters) throws -> NWListener = { try NWListener(using: $0) }
    public var port: NWEndpoint.Port? { current?.port }

    public init() {}

    /// Change only the Bonjour TXT record. Keep the bound port and existing channels.
    func updateAdvertisement(_ record: NWTXTRecord) {
        current?.service?.txtRecordObject = record
    }

    /// Omit the advertisement to bind only on loopback for local tests.
    public func start(service: NearbyService, room: UUID, key: Curve25519.KeyAgreement.PrivateKey,
                      advertisement: NWTXTRecord?, stateChanged: @escaping @MainActor (State) -> Void,
                      accept: @escaping @MainActor (NearbyChannel) -> Void) throws {
        guard current == nil else { return }
        let parameters = NearbyService.parameters()
        if advertisement == nil {
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        }
        let listener = try makeListener(parameters)
        if let advertisement {
            listener.service = NWListener.Service(name: room.uuidString, type: service.type, txtRecord: advertisement)
            listener.serviceRegistrationUpdateHandler = { [weak self, weak listener] change in
                guard case .add = change else { return }
                Task { @MainActor [weak self] in
                    guard let self, let listener, current === listener else { return }
                    stateChanged(.advertised)
                }
            }
        }
        current = listener
        let deliver: @MainActor (NWConnection) -> Void = { connection in
            accept(NearbyChannel(accepting: connection, room: room, key: key))
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            Task { @MainActor [weak self] in
                guard let self, let listener, current === listener else { connection.cancel(); return }
                deliver(connection)
            }
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor [weak self] in
                guard let self, let listener, current === listener else { return }
                switch state {
                case .ready: stateChanged(.ready)
                case .waiting: stateChanged(.waiting)
                case .failed:
                    cancel()
                    stateChanged(.failed)
                default: break
                }
            }
        }
        listener.start(queue: .main)
    }

    public func cancel() {
        let previous = current
        current = nil
        previous?.cancel()
    }
}
