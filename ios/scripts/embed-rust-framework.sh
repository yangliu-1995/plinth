#!/bin/bash
set -euo pipefail

framework="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/PlinthCore.framework"
mkdir -p "$(dirname "$framework")"
ditto "$DERIVED_FILE_DIR/PlinthCore.framework" "$framework"

if [[ "${CODE_SIGNING_ALLOWED:-NO}" == YES && -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]]; then
    /usr/bin/codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none "$framework"
fi
