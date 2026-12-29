import SwiftUI

@main
struct PlinthApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { configuration in
            EditorView(document: configuration.$document, isEditable: configuration.isEditable)
        }
    }
}
