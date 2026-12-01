import Foundation

/// Parses `<version>` entries from Maven `maven-metadata.xml` documents.
enum MavenMetadataParser {
    static func parseVersions(from data: Data) throws -> [String] {
        let delegate = ParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw parser.parserError ?? NSError(
                domain: "Blocksmith.MavenMetadataParser",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Malformed maven-metadata.xml document."]
            )
        }
        return delegate.versions
    }
}

private final class ParserDelegate: NSObject, XMLParserDelegate {
    private(set) var versions: [String] = []
    private var insideVersions = false
    private var currentElement = ""
    private var currentText = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        currentText = ""
        if elementName == "versions" {
            insideVersions = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideVersions && currentElement == "version" {
            currentText += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if insideVersions && elementName == "version" {
            let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                versions.append(trimmed)
            }
        } else if elementName == "versions" {
            insideVersions = false
        }
        currentElement = ""
        currentText = ""
    }
}
