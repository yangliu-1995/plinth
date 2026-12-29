#ifndef PLINTH_CORE_H
#define PLINTH_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PlinthDocument PlinthDocument;

typedef struct {
    uint8_t *data;
    size_t len;
} PlinthBuffer;

typedef struct {
    size_t anchor;
    size_t head;
} PlinthSelection;

// Use one live handle per document. Confine its calls to one thread at a time.
// Input byte slices are borrowed only for the call. They must be UTF-8 and may
// contain NUL bytes. A zero length permits a NULL data pointer.
PlinthDocument *plinth_document_new(const uint8_t *data, size_t len);
void plinth_document_free(PlinthDocument *doc);

// Input is the committed source, with selection offsets in UTF-16 code units.
// Returns false for invalid text or selections and leaves the document intact.
bool plinth_document_update(PlinthDocument *doc, const uint8_t *data, size_t len,
                            size_t before_anchor, size_t before_head,
                            size_t after_anchor, size_t after_head);

// Returned buffers are independent of the document. Release each once.
PlinthBuffer plinth_document_text(const PlinthDocument *doc);
PlinthBuffer plinth_document_preview(const PlinthDocument *doc);
void plinth_buffer_free(PlinthBuffer buffer);

// The output selection is written only on success and uses UTF-16 code units.
bool plinth_document_undo(PlinthDocument *doc, PlinthSelection *selection);
bool plinth_document_redo(PlinthDocument *doc, PlinthSelection *selection);
bool plinth_document_can_undo(const PlinthDocument *doc);
bool plinth_document_can_redo(const PlinthDocument *doc);

#ifdef __cplusplus
}
#endif
#endif
