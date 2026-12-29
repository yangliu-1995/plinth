import SwiftUI

struct PreviewBlock: Decodable {
    struct Run: Decodable {
        let text: String
        let style: String
    }

    let kind: String
    let level: Int
    let runs: [Run]
}

struct MarkdownPreview: View {
    let session: RustDocument

    @State private var blocks: [PreviewBlock]?
    @State private var hasError = false

    var body: some View {
        Group {
            if hasError {
                ContentUnavailableView("preview.failed", systemImage: "exclamationmark.circle")
            } else if let blocks {
                if blocks.isEmpty {
                    ContentUnavailableView("preview.empty", systemImage: "doc.text")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(blocks.indices, id: \.self) { index in
                                preview(blocks[index])
                            }
                        }
                        .frame(maxWidth: 720, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity)
                        .textSelection(.enabled)
                    }
                }
            } else {
                ProgressView()
                    .accessibilityLabel("preview.loading")
            }
        }
        .accessibilityIdentifier("markdown-preview")
        .task(id: session.revision) {
            do {
                try await Task.sleep(for: .milliseconds(120))
                blocks = try session.preview()
                hasError = false
            } catch is CancellationError {
                // A newer revision or a closed preview makes this task obsolete.
            } catch {
                hasError = true
            }
        }
    }

    @ViewBuilder
    private func preview(_ block: PreviewBlock) -> some View {
        switch block.kind {
        case "heading":
            Text(attributed(block.runs, font: headingFont(block.level)))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 4)
        case "quote":
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(.secondary.opacity(0.35))
                    .frame(width: 3)
                    .accessibilityHidden(true)
                Text(attributed(block.runs))
                    .foregroundStyle(.secondary)
            }
        case "code", "table", "math":
            ScrollView(.horizontal) {
                Text(attributed(block.runs, font: .system(.callout, design: .monospaced)))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(12)
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        case "list", "task":
            Text(attributed(block.runs))
                .padding(.leading, CGFloat(min(6, max(0, block.level))) * 14)
        case "line":
            Divider()
                .accessibilityHidden(true)
        default:
            Text(attributed(block.runs))
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .largeTitle.bold()
        case 2: .title.bold()
        case 3: .title2.bold()
        case 4: .title3.bold()
        default: .headline
        }
    }

    private func attributed(_ runs: [PreviewBlock.Run], font: Font = .body) -> AttributedString {
        var output = AttributedString()
        for run in runs {
            var text = AttributedString(run.text)
            text.font = font
            switch run.style {
            case "strong":
                text.font = font.bold()
            case "emphasis":
                text.font = font.italic()
            case "strongEmphasis":
                text.font = font.bold().italic()
            case "code":
                text.font = .system(.body, design: .monospaced)
            case "strike":
                text.strikethroughStyle = .single
            case "link":
                text.foregroundColor = .accentColor
                text.underlineStyle = .single
            default:
                break
            }
            output += text
        }
        return output
    }
}
