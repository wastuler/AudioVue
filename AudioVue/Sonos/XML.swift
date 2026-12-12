import Foundation

enum XML {
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
         .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// Returns the text of every leaf element (first occurrence wins).
    /// Keys are local names (`CurrentVolume`) unless `keepPrefix` is true (`dc:title`).
    /// Escaped XML inside a value (e.g. `TrackMetaData`, `ZoneGroupState`) comes back unescaped,
    /// ready to be parsed again.
    static func leafValues(in data: Data, keepPrefix: Bool = false) -> [String: String] {
        let collector = LeafCollector(keepPrefix: keepPrefix)
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.parse()
        return collector.values
    }

    static func leafValues(in string: String, keepPrefix: Bool = false) -> [String: String] {
        leafValues(in: Data(string.utf8), keepPrefix: keepPrefix)
    }
}

private final class LeafCollector: NSObject, XMLParserDelegate {
    let keepPrefix: Bool
    private(set) var values: [String: String] = [:]
    private var text = ""
    private var hasChildStack: [Bool] = []

    init(keepPrefix: Bool) { self.keepPrefix = keepPrefix }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if !hasChildStack.isEmpty { hasChildStack[hasChildStack.count - 1] = true }
        hasChildStack.append(false)
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let hadChildren = hasChildStack.popLast() ?? false
        defer { text = "" }
        guard !hadChildren else { return }
        let key = keepPrefix
            ? elementName
            : (elementName.split(separator: ":").last.map(String.init) ?? elementName)
        if values[key] == nil { values[key] = text }
    }
}

/// Parses the XML returned by ZoneGroupTopology.GetZoneGroupState into groups of visible speakers.
final class ZoneGroupStateParser: NSObject, XMLParserDelegate {
    private struct RawMember { let uuid: String; let name: String; let host: String; let hidden: Bool }
    private struct RawGroup { let id: String; let coordinator: String; var members: [RawMember] }

    private var groups: [RawGroup] = []
    private var current: RawGroup?

    static func parse(_ xml: String) -> [ZoneGroup] {
        let delegate = ZoneGroupStateParser()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = delegate
        parser.parse()
        return delegate.groups.compactMap { raw in
            let visible = raw.members.filter { !$0.hidden }
            guard let coord = visible.first(where: { $0.uuid == raw.coordinator }) else { return nil }
            let others = visible.filter { $0.uuid != raw.coordinator }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            let speakers = ([coord] + others).map { Speaker(id: $0.uuid, name: $0.name, host: $0.host) }
            return ZoneGroup(groupID: raw.id, members: speakers)
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        switch elementName {
        case "ZoneGroup":
            current = RawGroup(id: a["ID"] ?? "", coordinator: a["Coordinator"] ?? "", members: [])
        case "ZoneGroupMember":
            guard current != nil,
                  let uuid = a["UUID"],
                  let host = a["Location"].flatMap(URL.init(string:))?.host else { return }
            let hidden = a["Invisible"] == "1" || a["IsZoneBridge"] == "1"
            current?.members.append(RawMember(uuid: uuid, name: a["ZoneName"] ?? uuid, host: host, hidden: hidden))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "ZoneGroup", let group = current {
            groups.append(group)
            current = nil
        }
    }
}

/// Parses DIDL-Lite (e.g. a ContentDirectory Browse result) into one dictionary per
/// <item>/<container>. Keys are qualified child names ("dc:title", "res", "r:resMD");
/// the element's own id attribute is stored under "@id". Escaped XML inside a child
/// (such as r:resMD) comes back unescaped, ready to send as metadata.
final class DIDLItemParser: NSObject, XMLParserDelegate {
    private var items: [[String: String]] = []
    private var current: [String: String]?
    private var depth = 0          // depth inside the current item
    private var text = ""

    static func parse(_ didl: String) -> [[String: String]] {
        let delegate = DIDLItemParser()
        let parser = XMLParser(data: Data(didl.utf8))
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        if current == nil, elementName == "item" || elementName == "container" {
            current = ["@id": a["id"] ?? ""]
            depth = 0
            return
        }
        guard current != nil else { return }
        depth += 1
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if current != nil { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        guard current != nil else { return }
        if depth == 0, elementName == "item" || elementName == "container" {
            if let item = current { items.append(item) }
            current = nil
            return
        }
        if depth == 1, current?[elementName] == nil {
            current?[elementName] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        depth -= 1
        text = ""
    }
}
