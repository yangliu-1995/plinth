import Foundation
import Observation

private final class RustDocumentHandle {
    let pointer: OpaquePointer

    init?(text: String) {
        var text = text
        guard let pointer = text.withUTF8({
            plinth_document_new($0.baseAddress, $0.count)
        }) else {
            return nil
        }
        self.pointer = pointer
    }

    deinit {
        plinth_document_free(pointer)
    }
}

@MainActor
@Observable
final class RustDocument {
    private(set) var revision = 0
    private(set) var text: String
    private(set) var canUndo = false
    private(set) var canRedo = false

    @ObservationIgnored private var handle: RustDocumentHandle
    @ObservationIgnored private var cachedPreview: [PreviewBlock]?

    init?(text: String) {
        guard let handle = RustDocumentHandle(text: text) else { return nil }
        self.handle = handle
        self.text = text
    }

    func replaceFromDisk(_ text: String) -> Bool {
        guard let handle = RustDocumentHandle(text: text) else { return false }
        self.handle = handle
        didChange(text)
        return true
    }

    func update(text: String, before: NSRange, after: NSRange) -> Bool {
        var text = text
        let changed = text.withUTF8 {
            plinth_document_update(
                handle.pointer, $0.baseAddress, $0.count,
                before.location, NSMaxRange(before),
                after.location, NSMaxRange(after)
            )
        }
        if changed {
            didChange(text)
        }
        return changed
    }

    func restore(redo: Bool) -> NSRange? {
        var selection = PlinthSelection(anchor: 0, head: 0)
        let restored = redo
            ? plinth_document_redo(handle.pointer, &selection)
            : plinth_document_undo(handle.pointer, &selection)
        guard restored else { return nil }

        let bytes = Self.consume(plinth_document_text(handle.pointer))
        didChange(String(decoding: bytes, as: UTF8.self))
        return NSRange(
            location: min(selection.anchor, selection.head),
            length: abs(selection.head - selection.anchor)
        )
    }

    func preview() throws -> [PreviewBlock] {
        if let cachedPreview {
            return cachedPreview
        }
        let data = Self.consume(plinth_document_preview(handle.pointer))
        let preview = try JSONDecoder().decode([PreviewBlock].self, from: data)
        cachedPreview = preview
        return preview
    }

    private func didChange(_ text: String) {
        self.text = text
        cachedPreview = nil
        canUndo = plinth_document_can_undo(handle.pointer)
        canRedo = plinth_document_can_redo(handle.pointer)
        revision += 1
    }

    private static func consume(_ buffer: PlinthBuffer) -> Data {
        defer { plinth_buffer_free(buffer) }
        guard let data = buffer.data, buffer.len > 0 else { return Data() }
        return Data(bytes: data, count: buffer.len)
    }
}

extension String {
    func hasSameUTF8(as other: String) -> Bool {
        utf8.elementsEqual(other.utf8)
    }
}
