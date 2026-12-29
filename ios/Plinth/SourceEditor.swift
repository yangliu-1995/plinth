import SwiftUI
import UIKit

@MainActor
final class SourceEditorActions {
    fileprivate weak var view: SourceTextView?

    func finishComposition() {
        view?.unmarkText()
    }

    func closeKeyboard() {
        finishComposition()
        view?.resignFirstResponder()
    }

    func find() {
        finishComposition()
        view?.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    var selection: NSRange? { view?.selectedRange }
}

struct SourceEditor: UIViewRepresentable {
    let text: String
    let revision: Int
    let restoreSelection: NSRange?
    let isEditable: Bool
    let actions: SourceEditorActions
    let onEdit: (String, NSRange, NSRange) -> Bool
    let onRestore: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> SourceTextView {
        let view = SourceTextView()
        view.backgroundColor = .systemBackground
        view.textColor = .label
        view.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: .monospacedSystemFont(ofSize: 16, weight: .regular)
        )
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 18, left: 15, bottom: 18, right: 15)
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.smartDashesType = .no
        view.smartQuotesType = .no
        view.smartInsertDeleteType = .no
        view.autocapitalizationType = .none
        view.isFindInteractionEnabled = true
        view.accessibilityLabel = String(localized: "editor.source.accessibility")
        view.isEditable = isEditable

        context.coordinator.applyInitialText(to: view)
        view.delegate = context.coordinator
        view.compositionDidEnd = { [weak coordinator = context.coordinator] view in
            coordinator?.commitText(in: view)
        }
        view.restoreHistory = { [weak coordinator = context.coordinator] redo in
            coordinator?.parent.onRestore(redo)
        }
        actions.view = view
        return view
    }

    func updateUIView(_ view: SourceTextView, context: Context) {
        context.coordinator.parent = self
        view.isEditable = isEditable
        context.coordinator.applyUpdate(to: view)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: SourceEditor
        private var committedText: String
        private var committedSelection = NSRange(location: 0, length: 0)
        private var pendingSelection: NSRange?
        private var revision: Int
        private var applyingText = false

        init(_ parent: SourceEditor) {
            self.parent = parent
            committedText = parent.text
            revision = parent.revision
        }

        func applyInitialText(to view: UITextView) {
            apply(parent.text, selection: parent.restoreSelection ?? committedSelection, to: view)
        }

        func applyUpdate(to view: UITextView) {
            guard view.markedTextRange == nil, revision != parent.revision else { return }
            revision = parent.revision
            guard !committedText.hasSameUTF8(as: parent.text) else { return }
            apply(parent.text, selection: parent.restoreSelection ?? committedSelection, to: view)
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            if pendingSelection == nil {
                pendingSelection = selection(textView.selectedRange, in: committedText)
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            commitText(in: textView)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !applyingText, pendingSelection == nil, textView.markedTextRange == nil else {
                return
            }
            committedSelection = selection(textView.selectedRange, in: committedText)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            commitText(in: textView)
        }

        func commitText(in view: UITextView) {
            // UIKit owns the marked range while an input method is composing text.
            guard !applyingText, view.markedTextRange == nil else { return }
            let text = view.text ?? ""
            let before = pendingSelection ?? committedSelection
            let after = selection(view.selectedRange, in: text)
            pendingSelection = nil

            if text.hasSameUTF8(as: committedText) {
                committedSelection = after
                return
            }

            if parent.onEdit(text, before, after) {
                committedText = text
                committedSelection = after
            } else {
                apply(committedText, selection: before, to: view)
            }
        }

        private func apply(_ text: String, selection requested: NSRange, to view: UITextView) {
            applyingText = true
            committedText = text
            committedSelection = selection(requested, in: text)
            pendingSelection = nil
            view.text = text
            view.selectedRange = committedSelection
            applyingText = false
        }

        private func selection(_ range: NSRange, in text: String) -> NSRange {
            let units = text as NSString
            let offset = min(units.length, range.location)
            let end = offset + min(units.length - offset, range.length)

            // The Rust bridge accepts UTF-16 offsets at scalar boundaries.
            func boundary(_ index: Int) -> Int {
                guard index > 0, index < units.length else { return index }
                let high = units.character(at: index - 1)
                let low = units.character(at: index)
                return (0xD800...0xDBFF).contains(high) && (0xDC00...0xDFFF).contains(low)
                    ? index - 1
                    : index
            }

            let start = boundary(offset)
            return NSRange(location: start, length: boundary(end) - start)
        }
    }
}

final class SourceTextView: UITextView {
    var compositionDidEnd: ((SourceTextView) -> Void)?
    var restoreHistory: ((Bool) -> Void)?

    // Rust owns edit history. Disable the text view's independent undo stack.
    override var undoManager: UndoManager? { nil }

    override var keyCommands: [UIKeyCommand]? {
        let undo = UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoEdit))
        undo.wantsPriorityOverSystemBehavior = true
        let redo = UIKeyCommand(
            input: "z", modifierFlags: [.command, .shift], action: #selector(redoEdit)
        )
        redo.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [undo, redo]
    }

    override func unmarkText() {
        super.unmarkText()
        compositionDidEnd?(self)
    }

    @objc private func undoEdit() {
        restoreHistory?(false)
    }

    @objc private func redoEdit() {
        restoreHistory?(true)
    }
}
