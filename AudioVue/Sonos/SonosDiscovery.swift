import Foundation
import Network

/// Finds Sonos speakers via Bonjour (`_sonos._tcp`) and reports their IPv4 addresses.
///
/// Bonjour is used instead of SSDP multicast because SSDP needs Apple's restricted
/// `com.apple.developer.networking.multicast` entitlement, while Bonjour only needs
/// `NSBonjourServices` + `NSLocalNetworkUsageDescription` in Info.plist.
/// Finding a single speaker is enough — the rest of the system comes from its topology.
@MainActor
final class SonosDiscovery {
    var onHostFound: ((String) -> Void)?

    private var browser: NWBrowser?
    private var resolving: [NWConnection] = []

    func start() {
        guard browser == nil else { return }
        let params = NWParameters()
        params.includePeerToPeer = false

        let browser = NWBrowser(for: .bonjour(type: "_sonos._tcp", domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {   // handlers run on .main
                for result in results { self?.resolve(result.endpoint) }
            }
        }
        browser.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                print("Sonos discovery failed: \(error)")
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        resolving.forEach { $0.cancel() }
        resolving.removeAll()
    }

    /// Bonjour gives us a service name; open (and immediately close) a TCP connection to learn its IP.
    private func resolve(_ endpoint: NWEndpoint) {
        let params = NWParameters.tcp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: params)
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let connection else { return }
            switch state {
            case .ready:
                if case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint {
                    // Strip any interface scope suffix such as "%en0".
                    let address = String("\(host)".split(separator: "%").first ?? "")
                    MainActor.assumeIsolated {   // handlers run on .main
                        if !address.isEmpty { self?.onHostFound?(address) }
                    }
                }
                connection.cancel()
            case .failed, .cancelled:
                MainActor.assumeIsolated {   // handlers run on .main
                    self?.resolving.removeAll { $0 === connection }
                }
            default:
                break
            }
        }
        resolving.append(connection)
        connection.start(queue: .main)
    }
}
