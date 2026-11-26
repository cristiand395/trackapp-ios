#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Domain/PageMeta.swift \
  Tests/PageMetaRegression.swift \
  -o "$CHECK_DIR/page-meta-regression"

"$CHECK_DIR/page-meta-regression"
