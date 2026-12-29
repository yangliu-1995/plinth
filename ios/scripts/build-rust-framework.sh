#!/bin/bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
toolchain="$(sed -nE 's/^channel[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$repo_root/rust-toolchain.toml")"
: "${toolchain:?Missing Rust channel in rust-toolchain.toml}"
: "${IPHONEOS_DEPLOYMENT_TARGET:?Missing iOS deployment target}"
: "${CURRENT_PROJECT_VERSION:?Missing Xcode build number}"
cd "$repo_root"

if ! command -v rustup >/dev/null; then
    echo "error: Install rustup to build the Plinth Rust core." >&2
    exit 1
fi
cargo_path="$(rustup which --toolchain "$toolchain" cargo)"
export PATH="$(dirname "$cargo_path"):$PATH"

export SDKROOT="$(xcrun --sdk "$PLATFORM_NAME" --show-sdk-path)"
export CARGO_TARGET_DIR="$DERIVED_FILE_DIR/rust"
export IPHONEOS_DEPLOYMENT_TARGET

framework="$DERIVED_FILE_DIR/PlinthCore.framework"
app_info="$DERIVED_FILE_DIR/Plinth-Info.plist"
version="$(tr -d '\r\n' < VERSION)"
read -r -a architectures <<< "$ARCHS"
libraries=()

for arch in "${architectures[@]}"; do
    case "$PLATFORM_NAME/$arch" in
        iphoneos/arm64) rust_target=aarch64-apple-ios ;;
        iphonesimulator/arm64) rust_target=aarch64-apple-ios-sim ;;
        iphonesimulator/x86_64) rust_target=x86_64-apple-ios ;;
        *)
            echo "error: Plinth Core does not support $arch on $PLATFORM_NAME." >&2
            exit 1
            ;;
    esac

    "$cargo_path" rustc --locked --release -p plinth-ios-core \
        --target "$rust_target" -- \
        -C strip=none \
        -C link-arg=-Wl,-install_name,@rpath/PlinthCore.framework/PlinthCore
    libraries+=("$CARGO_TARGET_DIR/$rust_target/release/libplinth_ios_core.dylib")
done

mkdir -p "$framework"
if [[ ${#libraries[@]} -eq 1 ]]; then
    install -m 755 "${libraries[0]}" "$framework/PlinthCore"
else
    xcrun lipo -create "${libraries[@]}" -output "$framework/PlinthCore"
fi

cat > "$framework/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PlinthCore</string>
    <key>CFBundleIdentifier</key>
    <string>${PRODUCT_BUNDLE_IDENTIFIER}.core</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PlinthCore</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>$version</string>
    <key>CFBundleVersion</key>
    <string>$CURRENT_PROJECT_VERSION</string>
    <key>MinimumOSVersion</key>
    <string>$IPHONEOS_DEPLOYMENT_TARGET</string>
</dict>
</plist>
PLIST

cp "$SRCROOT/Plinth/Info.plist" "$app_info"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $version" "$app_info"
