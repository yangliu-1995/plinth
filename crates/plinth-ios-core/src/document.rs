use plinth_core::{EditKind, History, Selection, edit};
use ropey::Rope;

pub(crate) struct Document {
    pub(crate) source: Rope,
    pub(crate) history: History,
}

impl Document {
    pub(crate) fn new(source: &str) -> Self {
        Self {
            source: Rope::from_str(source),
            history: History::default(),
        }
    }

    pub(crate) fn update(
        &mut self,
        source: &str,
        before: [usize; 2],
        after: [usize; 2],
    ) -> Option<()> {
        let before = Selection::new(
            rope_char_at_utf16(&self.source, before[0])?,
            rope_char_at_utf16(&self.source, before[1])?,
        );

        // UIKit proposes intermediate edits for composition and autocorrection.
        // Diff the committed snapshot so history stores only the changed span.
        let (start, prefix_bytes) = self
            .source
            .chars()
            .zip(source.chars())
            .take_while(|(a, b)| a == b)
            .fold((0, 0), |(count, bytes), (_, c)| {
                (count + 1, bytes + c.len_utf8())
            });
        let mut old_end = self.source.len_chars();
        let mut new_end = source.len();
        let mut old_suffix = self.source.chars_at(old_end);
        for c in source[prefix_bytes..].chars().rev() {
            if old_end <= start || old_suffix.prev() != Some(c) {
                break;
            }
            old_end -= 1;
            new_end -= c.len_utf8();
        }

        let inserted = &source[prefix_bytes..new_end];
        // A Rope clone shares the untouched nodes. Validate the new selection
        // against the candidate before changing the document or undo history.
        let mut next = self.source.clone();
        let mut transaction = edit::replace_selection(
            &self.source,
            Selection::new(start, old_end),
            inserted,
            EditKind::Other,
        );
        transaction.apply(&mut next);
        transaction.before = before;
        transaction.after = Selection::new(
            rope_char_at_utf16(&next, after[0])?,
            rope_char_at_utf16(&next, after[1])?,
        );
        if start == old_end
            && before == Selection::point(start)
            && transaction.after == Selection::point(start + 1)
            && inserted.chars().count() == 1
        {
            transaction.kind = EditKind::Typing;
        }
        self.source = next;
        self.history.push(transaction);
        Some(())
    }
}

// Ropey rounds down inside a surrogate pair. The bridge accepts only actual
// scalar boundaries so a malformed UIKit range cannot target another character.
fn rope_char_at_utf16(source: &Rope, units: usize) -> Option<usize> {
    if units > source.len_utf16_cu() {
        return None;
    }
    let chars = source.utf16_cu_to_char(units);
    (source.char_to_utf16_cu(chars) == units).then_some(chars)
}
