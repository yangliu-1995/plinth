use std::{ptr, slice, str};

use crate::{document::Document, preview};

/// Opaque editing session owned by the Swift host.
pub struct PlinthDocument(Document);

/// A Rust-owned byte buffer. Free it through `plinth_buffer_free`.
#[repr(C)]
pub struct PlinthBuffer {
    /// Beginning of the byte buffer, or null for an empty buffer.
    pub data: *mut u8,
    /// Length in bytes.
    pub len: usize,
}

impl PlinthBuffer {
    fn new(bytes: Vec<u8>) -> Self {
        let len = bytes.len();
        let data = if len == 0 {
            ptr::null_mut()
        } else {
            Box::into_raw(bytes.into_boxed_slice()).cast::<u8>()
        };
        Self { data, len }
    }
}

/// A selection expressed in UTF-16 code units.
#[repr(C)]
pub struct PlinthSelection {
    /// Fixed endpoint.
    pub anchor: usize,
    /// Active endpoint.
    pub head: usize,
}

unsafe fn input<'a>(data: *const u8, len: usize) -> Option<&'a str> {
    if len == 0 {
        return Some("");
    }
    if data.is_null() || len > isize::MAX as usize {
        return None;
    }
    // SAFETY: The caller supplies a readable, immutable slice for this call.
    str::from_utf8(unsafe { slice::from_raw_parts(data, len) }).ok()
}

/// Create a session, or return null if the input is not valid UTF-8.
///
/// # Safety
/// Nonempty input must point to `len` readable bytes for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_new(data: *const u8, len: usize) -> *mut PlinthDocument {
    // SAFETY: The C caller supplies the slice described above.
    unsafe { input(data, len) }.map_or(ptr::null_mut(), |source| {
        Box::into_raw(Box::new(PlinthDocument(Document::new(source))))
    })
}

/// Free a document session.
///
/// # Safety
/// The handle must be null or a live handle returned by `plinth_document_new`.
/// After this call it must never be used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_free(doc: *mut PlinthDocument) {
    if !doc.is_null() {
        // SAFETY: The caller hands ownership of this live allocation back.
        drop(unsafe { Box::from_raw(doc) });
    }
}

/// Commit the source snapshot as one edit with its before and after selections.
///
/// # Safety
/// `doc` must be null or a live exclusively accessed handle. Nonempty input
/// must point to `len` readable bytes that do not alias the document.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_update(
    doc: *mut PlinthDocument,
    data: *const u8,
    len: usize,
    before_anchor: usize,
    before_head: usize,
    after_anchor: usize,
    after_head: usize,
) -> bool {
    // SAFETY: The caller supplies a live, exclusively accessed handle and a separate slice.
    let (Some(doc), Some(source)) = (unsafe { doc.as_mut() }, unsafe { input(data, len) }) else {
        return false;
    };
    doc.0
        .update(
            source,
            [before_anchor, before_head],
            [after_anchor, after_head],
        )
        .is_some()
}

/// Copy the current original Markdown source.
///
/// # Safety
/// `doc` must be null or a live handle with no concurrent mutation.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_text(doc: *const PlinthDocument) -> PlinthBuffer {
    // SAFETY: The caller keeps the handle alive and immutable for the call.
    let bytes = unsafe { doc.as_ref() }.map_or_else(Vec::new, |doc| {
        doc.0.source.chunks().flat_map(str::bytes).collect()
    });
    PlinthBuffer::new(bytes)
}

/// Render Markdown to JSON blocks for a native preview.
///
/// # Safety
/// `doc` must be null or a live handle with no concurrent mutation.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_preview(doc: *const PlinthDocument) -> PlinthBuffer {
    // SAFETY: The caller keeps the handle alive and immutable for the call.
    let bytes = unsafe { doc.as_ref() }
        .map_or_else(Vec::new, |doc| preview::render(&doc.0.source.to_string()));
    PlinthBuffer::new(bytes)
}

/// Free a returned byte buffer.
///
/// # Safety
/// The buffer must be passed exactly as returned by the bridge and freed once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_buffer_free(buffer: PlinthBuffer) {
    if !buffer.data.is_null() {
        let slice = ptr::slice_from_raw_parts_mut(buffer.data, buffer.len);
        // SAFETY: The buffer was allocated as a boxed slice and ownership is returned once.
        drop(unsafe { Box::from_raw(slice) });
    }
}

/// Undo one edit and write the restored selection on success.
///
/// # Safety
/// Both pointers must be null or valid, mutually disjoint, exclusively
/// accessible pointers. The selection pointer must be writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_undo(
    doc: *mut PlinthDocument,
    selection: *mut PlinthSelection,
) -> bool {
    // SAFETY: This entry point's pointer requirements cover the history helper.
    unsafe { restore(doc, selection, false) }
}

/// Redo one edit and write the restored selection on success.
///
/// # Safety
/// Both pointers must be null or valid, mutually disjoint, exclusively
/// accessible pointers. The selection pointer must be writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_redo(
    doc: *mut PlinthDocument,
    selection: *mut PlinthSelection,
) -> bool {
    // SAFETY: This entry point's pointer requirements cover the history helper.
    unsafe { restore(doc, selection, true) }
}

unsafe fn restore(doc: *mut PlinthDocument, selection: *mut PlinthSelection, redo: bool) -> bool {
    if selection.is_null() {
        return false;
    }
    // SAFETY: The caller guarantees exclusive access to the live handle.
    let Some(doc) = (unsafe { doc.as_mut() }) else {
        return false;
    };
    let Document { source, history } = &mut doc.0;
    let restored = if redo {
        history.redo(source)
    } else {
        history.undo(source)
    };
    let Some(restored) = restored else {
        return false;
    };
    // SAFETY: The selection pointer is valid for a write and does not alias the document.
    unsafe {
        selection.write(PlinthSelection {
            anchor: source.char_to_utf16_cu(restored.selection.anchor),
            head: source.char_to_utf16_cu(restored.selection.head),
        });
    }
    true
}

/// Whether the document has an edit to undo.
///
/// # Safety
/// `doc` must be null or a live handle with no concurrent mutation.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_can_undo(doc: *const PlinthDocument) -> bool {
    // SAFETY: The caller keeps the handle alive and immutable for the call.
    unsafe { doc.as_ref() }
        .is_some_and(|doc| doc.0.history.version() != doc.0.history.base_version())
}

/// Whether the document has an edit to redo.
///
/// # Safety
/// `doc` must be null or a live handle with no concurrent mutation.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn plinth_document_can_redo(doc: *const PlinthDocument) -> bool {
    // SAFETY: The caller keeps the handle alive and immutable for the call.
    unsafe { doc.as_ref() }.is_some_and(|doc| doc.0.history.redo_origin().is_some())
}
