# Plinth for iOS

Open `Plinth.xcodeproj` and select the shared **Plinth** scheme. The app supports iPhone and iPad on iOS 17 or later. Use the system document browser to create or open UTF-8 `.md` and `.markdown` files. Files opened in place are saved through the document browser. Source mode supports Find, and the history menu supports Undo and Redo. Select Preview to read the rendered document, or Split in a window with room for both panes.

The native preview covers headings, paragraphs, quotes, lists, task markers, tables, code and inline styles. Images display their alt text, links display as text, and math and diagrams display their source. Preview content stays offline and read-only. The iOS app uses the system document browser in place of the desktop workspace, terminal, extensions and export panels.

## Build

Install full Xcode and rustup. From the repository root, install the iOS target for the toolchain pinned in `rust-toolchain.toml`:

```sh
rustup target add aarch64-apple-ios
xcodebuild -project ios/Plinth.xcodeproj -scheme Plinth \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

For a signed device build, select your development team and use an available bundle identifier in Xcode. For a simulator build, add `aarch64-apple-ios-sim` on Apple silicon or `x86_64-apple-ios` on Intel with `rustup target add`, then select a simulator destination. Install both targets for a build that requests both architectures.

Xcode compiles `plinth-ios-core` as a Rust `cdylib`, links the app against `@rpath/PlinthCore.framework/PlinthCore`, and copies the framework into `Plinth.app/Frameworks`. Signed builds sign the framework before signing the enclosing app. `PlinthCore.h` defines the C interface and its ownership rules. The bridge uses the existing `plinth-core` transactions and `plinth-markdown` parser. UIKit owns active input method composition, and only committed text enters the Rust history. SwiftUI saves Markdown source through `FileDocument`.

The source is licensed under the repository's [GPL-3.0-or-later license](../LICENSE). The app includes the upstream license and [notices](../NOTICE).
