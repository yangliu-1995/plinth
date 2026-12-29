import SwiftUI
import UniformTypeIdentifiers

struct MarkdownDocument: FileDocument {
    static let readableContentTypes: [UTType] = [
        UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
    ]

    var text = ""
    private var hasByteOrderMark = false
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    init() {}

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }

        hasByteOrderMark = bytes.starts(with: Self.byteOrderMark)
        let contents = hasByteOrderMark ? bytes.dropFirst(Self.byteOrderMark.count) : bytes
        let text = String(decoding: contents, as: UTF8.self)
        guard text.utf8.elementsEqual(contents) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        var bytes = hasByteOrderMark ? Data(Self.byteOrderMark) : Data()
        bytes.append(contentsOf: text.utf8)
        return FileWrapper(regularFileWithContents: bytes)
    }
}
