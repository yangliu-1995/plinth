use plinth_markdown::{Block, IMAGE_MARK, Inline, Item, Style};
use serde::Serialize;

#[derive(Serialize)]
struct PreviewBlock {
    kind: &'static str,
    level: usize,
    runs: Vec<PreviewRun>,
}

#[derive(Serialize)]
struct PreviewRun {
    text: String,
    style: &'static str,
}

impl PreviewRun {
    fn plain(text: impl Into<String>) -> Self {
        Self {
            text: text.into(),
            style: "plain",
        }
    }
}

pub(crate) fn render(source: &str) -> Vec<u8> {
    let mut preview = Vec::new();
    for block in plinth_markdown::parse(source).blocks {
        append(&mut preview, &block, 0, "paragraph");
    }
    serde_json::to_vec(&preview).unwrap_or_default()
}

fn append(out: &mut Vec<PreviewBlock>, block: &Block, depth: usize, paragraph_kind: &'static str) {
    match block {
        Block::Paragraph(inline) => push(out, paragraph_kind, depth, inline_runs(inline)),
        Block::Heading(level, inline) => {
            push(out, "heading", usize::from(*level), inline_runs(inline));
        }
        Block::Quote(alert, blocks) => {
            if let Some(alert) = alert {
                push(
                    out,
                    "quote",
                    depth + 1,
                    vec![PreviewRun::plain(alert.title())],
                );
            }
            for child in blocks {
                append(out, child, depth + 1, "quote");
            }
        }
        Block::List(start, items) => {
            for (index, item) in items.iter().enumerate() {
                let number = start.map(|number| number.saturating_add(index as u64));
                append_item(out, item, number, depth);
            }
        }
        Block::Code { text, .. } => {
            push(out, "code", depth, vec![PreviewRun::plain(text)]);
        }
        Block::Math(text, _) => {
            push(out, "math", depth, vec![PreviewRun::plain(text)]);
        }
        Block::Rule(_) => push(out, "line", depth, Vec::new()),
        Block::Table(_, rows, _) => {
            for row in rows {
                let mut runs = Vec::new();
                for (index, cell) in row.iter().enumerate() {
                    if index != 0 {
                        runs.push(PreviewRun::plain("  │  "));
                    }
                    runs.extend(inline_runs(cell));
                }
                push(out, "table", depth, runs);
            }
        }
        Block::Footnote(label, blocks) => {
            push(
                out,
                "paragraph",
                depth,
                vec![PreviewRun::plain(format!("[{label}]"))],
            );
            for child in blocks {
                append(out, child, depth + 1, "paragraph");
            }
        }
        Block::Details {
            summary, blocks, ..
        } => {
            push(out, "paragraph", depth, inline_runs(summary));
            for child in blocks {
                append(out, child, depth + 1, "paragraph");
            }
        }
    }
}

fn append_item(out: &mut Vec<PreviewBlock>, item: &Item, number: Option<u64>, depth: usize) {
    if item.bare {
        for block in &item.blocks {
            append(out, block, depth, "paragraph");
        }
        return;
    }
    let (kind, marker) = match (item.task, number) {
        (Some(true), _) => ("task", "☑ ".into()),
        (Some(false), _) => ("task", "☐ ".into()),
        (None, Some(number)) => ("list", format!("{number}. ")),
        (None, None) => ("list", "• ".into()),
    };
    let mut runs = vec![PreviewRun::plain(marker)];
    let remaining = if let Some((Block::Paragraph(inline), rest)) = item.blocks.split_first() {
        runs.extend(inline_runs(inline));
        rest
    } else {
        &item.blocks
    };
    push(out, kind, depth, runs);
    for block in remaining {
        append(out, block, depth + 1, "paragraph");
    }
}

fn push(out: &mut Vec<PreviewBlock>, kind: &'static str, level: usize, runs: Vec<PreviewRun>) {
    out.push(PreviewBlock { kind, level, runs });
}

fn inline_runs(inline: &Inline) -> Vec<PreviewRun> {
    let mut images = inline.images.iter();
    inline
        .runs()
        .filter_map(|(range, style)| {
            let text = inline.text.get(range)?;
            let text = if text.contains(IMAGE_MARK) {
                // Transfer only labels to the app. The preview never loads a
                // file or remote resource named by a Markdown document.
                let mut label = String::new();
                for (index, part) in text.split(IMAGE_MARK).enumerate() {
                    if index != 0 {
                        label.push('▧');
                        if let Some(image) = images.next()
                            && !image.alt.is_empty()
                        {
                            label.push(' ');
                            label.push_str(&image.alt);
                        }
                    }
                    label.push_str(part);
                }
                label
            } else {
                text.to_owned()
            };
            Some(PreviewRun {
                text,
                style: style_name(style),
            })
        })
        .collect()
}

fn style_name(style: Style) -> &'static str {
    if style.has(Style::CODE) || style.has(Style::MATH) {
        "code"
    } else if style.has(Style::STRIKE) {
        "strike"
    } else {
        match (
            style.has(Style::STRONG),
            style.has(Style::EMPHASIS),
            style.link,
        ) {
            (true, true, _) => "strongEmphasis",
            (true, false, _) => "strong",
            (false, true, _) => "emphasis",
            (false, false, 0) => "plain",
            (false, false, _) => "link",
        }
    }
}
