//! Exercise the document bridge through the same C ABI used by the iOS app.
#![allow(
    unsafe_code,
    reason = "Call the C ABI with owned, live buffers and handles"
)]

use plinth_ios_core::{
    PlinthBuffer, PlinthDocument, PlinthSelection, plinth_buffer_free, plinth_document_can_redo,
    plinth_document_can_undo, plinth_document_free, plinth_document_new, plinth_document_preview,
    plinth_document_redo, plinth_document_text, plinth_document_undo, plinth_document_update,
};
use serde_json::Value;

struct Document(*mut PlinthDocument);

impl Document {
    fn new(text: &str) -> Self {
        // SAFETY: The input slice stays valid and readable until the call returns.
        let document = unsafe { plinth_document_new(text.as_ptr(), text.len()) };
        assert!(!document.is_null());
        Self(document)
    }

    fn text(&self) -> String {
        // SAFETY: This wrapper owns a live handle until Drop.
        read_buffer(unsafe { plinth_document_text(self.0) })
    }

    fn preview(&self) -> String {
        // SAFETY: This wrapper owns a live handle until Drop.
        read_buffer(unsafe { plinth_document_preview(self.0) })
    }
}

impl Drop for Document {
    fn drop(&mut self) {
        // SAFETY: Each handle is freed once, by its owning wrapper.
        unsafe { plinth_document_free(self.0) };
    }
}

fn read_buffer(buffer: PlinthBuffer) -> String {
    let bytes = if buffer.len == 0 {
        Vec::new()
    } else {
        assert!(!buffer.data.is_null());
        // SAFETY: The ABI returns an owned buffer with buffer.len readable bytes.
        unsafe { std::slice::from_raw_parts(buffer.data, buffer.len) }.to_vec()
    };
    // SAFETY: The buffer came from this ABI and has not been freed.
    unsafe { plinth_buffer_free(buffer) };
    String::from_utf8(bytes).expect("the bridge returns UTF-8")
}

#[test]
fn replacing_an_emoji_restores_text_and_utf16_selection_on_undo_and_redo() {
    let original = "甲😀乙\r\n末";
    let updated = "甲😃!乙\r\n末";
    let doc = Document::new(original);
    let mut selection = PlinthSelection { anchor: 0, head: 0 };

    // SAFETY: The document, input slice and selection are live for these calls.
    unsafe {
        assert!(!plinth_document_can_undo(doc.0));
        assert!(!plinth_document_can_redo(doc.0));
        assert!(plinth_document_update(
            doc.0,
            updated.as_ptr(),
            updated.len(),
            3,
            1,
            4,
            4,
        ));
        assert!(plinth_document_can_undo(doc.0));
        assert_eq!(doc.text(), updated);

        assert!(plinth_document_undo(doc.0, &mut selection));
        assert_eq!(doc.text(), original);
        assert_eq!((selection.anchor, selection.head), (3, 1));
        assert!(!plinth_document_can_undo(doc.0));
        assert!(plinth_document_can_redo(doc.0));

        assert!(plinth_document_redo(doc.0, &mut selection));
        assert_eq!(doc.text(), updated);
        assert_eq!((selection.anchor, selection.head), (4, 4));
        assert!(plinth_document_can_undo(doc.0));
        assert!(!plinth_document_can_redo(doc.0));
    }
}

#[test]
fn invalid_utf8_and_utf16_ranges_leave_text_and_history_unchanged() {
    let invalid_utf8 = [0xff];
    // SAFETY: The one-byte array is valid memory even though it is invalid UTF-8.
    assert!(unsafe { plinth_document_new(invalid_utf8.as_ptr(), invalid_utf8.len()) }.is_null());

    let original = "甲😀乙";
    let updated = "甲😃乙";
    let doc = Document::new(original);
    let invalid_updates = [
        (invalid_utf8.as_slice(), 0, 0),
        (updated.as_bytes(), 2, 0),
        (updated.as_bytes(), 0, 2),
        (updated.as_bytes(), usize::MAX, 0),
        (updated.as_bytes(), 0, usize::MAX),
    ];

    for (bytes, before, after) in invalid_updates {
        // SAFETY: The handle and the selected input slice are live.
        unsafe {
            assert!(!plinth_document_update(
                doc.0,
                bytes.as_ptr(),
                bytes.len(),
                before,
                before,
                after,
                after,
            ));
            assert!(!plinth_document_can_undo(doc.0));
            assert!(!plinth_document_can_redo(doc.0));
        }
        assert_eq!(doc.text(), original);
    }
}

#[test]
fn explicit_buffer_lengths_preserve_an_embedded_nul() {
    let original = "before\0after";
    let updated = "before\0甲after";
    let doc = Document::new(original);
    assert_eq!(doc.text(), original);

    // SAFETY: The handle stays live and the explicitly sized input is readable.
    assert!(unsafe { plinth_document_update(doc.0, updated.as_ptr(), updated.len(), 7, 7, 8, 8) });
    assert_eq!(doc.text(), updated);
}

#[test]
fn preview_contains_native_styles_and_omits_active_markup() {
    let doc = Document::new(
        "# Heading\n\nA **strong** word and [visible](javascript:alert%281%29).\n\n<script>alert(1)</script>",
    );
    let preview = doc.preview();
    let blocks: Value = serde_json::from_str(&preview).expect("the preview is JSON");
    let blocks = blocks
        .as_array()
        .expect("the preview is an array of blocks");
    assert_eq!(blocks[0]["kind"], "heading");
    assert_eq!(blocks[0]["level"], 1);
    assert_eq!(blocks[0]["runs"][0]["text"], "Heading");

    let runs = blocks[1]["runs"].as_array().expect("paragraph runs");
    assert!(
        runs.iter()
            .any(|run| run["text"] == "strong" && run["style"] == "strong")
    );
    let paragraph: String = runs
        .iter()
        .map(|run| run["text"].as_str().expect("preview run text"))
        .collect();
    assert!(paragraph.contains("visible"));
    assert!(!preview.contains("javascript:"));
    assert!(!preview.contains("<script"));
    assert!(!preview.contains("</script>"));
}
