import SwiftUI

struct EditorView: View {
    @Binding var document: MarkdownDocument
    let isEditable: Bool

    @State private var session: RustDocument?

    var body: some View {
        Group {
            if let session {
                DocumentEditor(document: $document, session: session, isEditable: isEditable)
            } else {
                ContentUnavailableView("editor.startFailed", systemImage: "exclamationmark.circle")
            }
        }
        .onAppear {
            if session == nil {
                session = RustDocument(text: document.text)
            }
        }
    }
}

private struct DocumentEditor: View {
    @Binding var document: MarkdownDocument
    let session: RustDocument
    let isEditable: Bool

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var actions = SourceEditorActions()
    @State private var requestedMode: Mode = .source
    @State private var restoreSelection: NSRange?
    @State private var hasEditError = false

    private enum Mode: Hashable {
        case source
        case preview
        case split
    }

    private struct SourceSnapshot: Equatable {
        let text: String

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.text.hasSameUTF8(as: rhs.text)
        }
    }

    private var supportsSplit: Bool { horizontalSizeClass == .regular }
    private var mode: Mode { requestedMode == .split && !supportsSplit ? .source : requestedMode }

    var body: some View {
        HStack(spacing: 0) {
            if mode != .preview {
                SourceEditor(
                    text: session.text,
                    revision: session.revision,
                    restoreSelection: restoreSelection,
                    isEditable: isEditable,
                    actions: actions,
                    onEdit: edit,
                    onRestore: restore
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if mode == .split {
                Divider()
            }

            if mode != .source {
                MarkdownPreview(session: session)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("editor.mode", selection: Binding(get: { mode }, set: setMode)) {
                Text("editor.source").tag(Mode.source)
                Text("editor.preview").tag(Mode.preview)
                if supportsSplit {
                    Text("editor.split").tag(Mode.split)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 420)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if mode != .preview {
                    Button {
                        actions.find()
                    } label: {
                        Label("editor.find", systemImage: "magnifyingglass")
                    }
                }

                if isEditable {
                    Menu {
                        Button {
                            restore(false)
                        } label: {
                            Label("editor.undo", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(!session.canUndo)

                        Button {
                            restore(true)
                        } label: {
                            Label("editor.redo", systemImage: "arrow.uturn.forward")
                        }
                        .disabled(!session.canRedo)
                    } label: {
                        Label("editor.history", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .alert("editor.editFailed", isPresented: $hasEditError) {
            Button("common.ok", role: .cancel) {}
        }
        .onChange(of: SourceSnapshot(text: document.text)) {
            if !document.text.hasSameUTF8(as: session.text) {
                if session.replaceFromDisk(document.text) {
                    restoreSelection = nil
                } else {
                    hasEditError = true
                }
            }
        }
    }

    private func setMode(_ newMode: Mode) {
        if newMode == .preview {
            actions.closeKeyboard()
            if let current = actions.selection {
                restoreSelection = current
            }
        }
        requestedMode = newMode
    }

    private func edit(_ text: String, before: NSRange, after: NSRange) -> Bool {
        guard isEditable else { return false }
        guard session.update(text: text, before: before, after: after) else {
            hasEditError = true
            return false
        }
        document.text = session.text
        return true
    }

    private func restore(_ redo: Bool) {
        guard isEditable else { return }
        actions.finishComposition()
        guard let selection = session.restore(redo: redo) else { return }
        restoreSelection = selection
        document.text = session.text
    }
}
