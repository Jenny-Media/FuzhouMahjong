import CryptoKit
import Foundation
import Network

/// One ordered, encrypted connection. The first guest frame is the guest's public key.
/// Games decide when a join has been accepted and decode their own message types.
@MainActor
public final class NearbyChannel {
    public var id: UUID { wire.id }
    public var opened: ((NearbyChannel) -> Void)?
    public var received: ((NearbyChannel, Data) -> Void)?
    public var ended: ((NearbyChannel) -> Void)?

    private let wire: NearbyWire
    private enum Handshake {
        case host(UUID, Curve25519.KeyAgreement.PrivateKey)
        case guest(Data)
    }
    private let handshake: Handshake
    private var cipher: NearbyCipher?

    init(accepting connection: NWConnection, room: UUID, key: Curve25519.KeyAgreement.PrivateKey) {
        wire = NearbyWire(connection)
        handshake = .host(room, key)
    }

    public init(connectingTo endpoint: NWEndpoint, room: UUID, hostKey: Data) throws {
        let key = Curve25519.KeyAgreement.PrivateKey()
        cipher = try NearbyCipher(own: key, peer: hostKey, room: room, host: false)
        handshake = .guest(key.publicKey.rawRepresentation)
        wire = NearbyWire(NWConnection(to: endpoint, using: NearbyService.parameters()))
    }

    /// A guest can persist its seat reservation before the first byte is sent.
    public func start(beforeHandshake: ((NearbyChannel) -> Bool)? = nil) {
        wire.opened = { [weak self] wire in
            guard let self, beforeHandshake?(self) != false else { wire.close(); return }
            if case .guest(let key) = handshake {
                guard wire.send(key) else { return }
                opened?(self)
            }
        }
        wire.received = { [weak self] wire, frame in
            guard let self else { wire.close(); return }
            do {
                if cipher == nil, case .host(let room, let key) = handshake {
                    cipher = try NearbyCipher(own: key, peer: frame, room: room, host: true)
                    opened?(self)
                    return
                }
                guard let message = try cipher?.open(frame) else { wire.close(); return }
                received?(self, message)
            } catch { wire.close() }
        }
        wire.ended = { [weak self] _ in
            guard let self else { return }
            ended?(self)
        }
        wire.start()
    }

    /// Returns whether the encrypted frame was queued, before any peer acknowledgement.
    @discardableResult
    public func send(_ message: some Encodable) -> Bool {
        do {
            guard let data = try cipher?.seal(JSONEncoder().encode(message)) else { return false }
            return wire.send(data)
        } catch {
            wire.close()
            return false
        }
    }

    public func accepted() { wire.accepted() }
    public func close() { wire.close() }
    public func finishSending() { wire.finishSending() }
}
