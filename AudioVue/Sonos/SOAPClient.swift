import Foundation

/// The Sonos UPnP services this app talks to. Every Sonos speaker exposes these on port 1400.
enum SonosService {
    case avTransport
    case renderingControl
    case groupRenderingControl
    case zoneGroupTopology
    case contentDirectory

    var path: String {
        switch self {
        case .avTransport:           return "/MediaRenderer/AVTransport/Control"
        case .renderingControl:      return "/MediaRenderer/RenderingControl/Control"
        case .groupRenderingControl: return "/MediaRenderer/GroupRenderingControl/Control"
        case .zoneGroupTopology:     return "/ZoneGroupTopology/Control"
        case .contentDirectory:      return "/MediaServer/ContentDirectory/Control"
        }
    }

    var urn: String {
        switch self {
        case .avTransport:           return "urn:schemas-upnp-org:service:AVTransport:1"
        case .renderingControl:      return "urn:schemas-upnp-org:service:RenderingControl:1"
        case .groupRenderingControl: return "urn:schemas-upnp-org:service:GroupRenderingControl:1"
        case .zoneGroupTopology:     return "urn:schemas-upnp-org:service:ZoneGroupTopology:1"
        case .contentDirectory:      return "urn:schemas-upnp-org:service:ContentDirectory:1"
        }
    }
}

enum SonosError: LocalizedError {
    case invalidHost(String)
    case upnpFault(action: String, code: String)
    case http(action: String, status: Int)
    case message(String)

    /// The UPnP error code, e.g. "701", if the speaker returned one.
    var upnpCode: String? {
        if case .upnpFault(_, let code) = self { return code }
        return nil
    }

    /// True when the speaker refused AudioVue outright (HTTP 401/403). Tested: this happens when
    /// UPnP is off in the Sonos app's Connection Security settings (HTTP 403). The Authentication
    /// and Guest Access settings don't affect AudioVue.
    var isBlockedBySonosSettings: Bool {
        if case .http(_, let status) = self { return status == 401 || status == 403 }
        return false
    }

    static let blockedMessage = "Your Sonos system is blocking AudioVue. In the Sonos app, go to Account ▸ Privacy & Security ▸ Connection Security, and turn UPnP on, then try again."

    var errorDescription: String? {
        if isBlockedBySonosSettings { return Self.blockedMessage }
        switch self {
        case .invalidHost(let host):          return "Invalid speaker address: \(host)"
        case .upnpFault(let action, "701"):   return "\(action) isn't available for what's playing right now."
        case .upnpFault(let action, "800"):   return "\(action) failed — this room is grouped. Try from the group's main room."
        case .upnpFault(let action, let code): return "\(action) failed (UPnP error \(code))"
        case .http(let action, let status):    return "\(action) failed (HTTP \(status))"
        case .message(let text):               return text
        }
    }
}

/// Minimal SOAP-over-HTTP client for a single speaker.
struct SOAPClient {
    let host: String
    var port = 1400

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config)
    }()

    /// Plain HTTP GET, e.g. for /xml/device_description.xml.
    func get(_ path: String) async throws -> Data {
        guard let url = URL(string: "http://\(host):\(port)\(path)") else {
            throw SonosError.invalidHost(host)
        }
        let (data, response) = try await Self.session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw SonosError.http(action: "GET \(path)", status: status) }
        return data
    }

    /// Calls `action` on `service` and returns every leaf element of the response, keyed by name.
    @discardableResult
    func call(_ service: SonosService,
              _ action: String,
              _ arguments: KeyValuePairs<String, String> = [:]) async throws -> [String: String] {
        guard let url = URL(string: "http://\(host):\(port)\(service.path)") else {
            throw SonosError.invalidHost(host)
        }

        let args = arguments.map { "<\($0.key)>\(XML.escape($0.value))</\($0.key)>" }.joined()
        let envelope = """
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" \
        s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">\
        <s:Body><u:\(action) xmlns:u="\(service.urn)">\(args)</u:\(action)></s:Body></s:Envelope>
        """

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\(service.urn)#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        request.httpBody = Data(envelope.utf8)

        let (data, response) = try await Self.session.data(for: request)
        let fields = XML.leafValues(in: data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        guard status == 200 else {
            if let code = fields["errorCode"] {
                throw SonosError.upnpFault(action: action, code: code)
            }
            throw SonosError.http(action: action, status: status)
        }
        return fields
    }
}
