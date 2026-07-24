#!/usr/bin/env bash
#
# Fast verification loop: builds and tests ONLY the pure-Swift core package.
#
# This runs with the Command Line Tools toolchain alone — no Xcode, no simulator, no iOS
# SDK — and completes in about a second. The iOS-dependent packages (persistence, UI) and
# the app target are deliberately excluded so a broken iOS manifest can never break this
# loop. Run it after every change to the core.
#
# It also guards the architecture's key invariant: TTApplication must never import SwiftUI,
# UIKit, or SwiftData, or its view models stop being testable here.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CORE="$ROOT/Packages/TravelTribeCore"

echo "==> Guarding TTApplication purity"
APP_SOURCES="$CORE/Sources/TTApplication"
if [ -d "$APP_SOURCES" ]; then
  # Anchored at line start (after optional whitespace) so a prose comment mentioning
  # "import SwiftUI" is not mistaken for an actual import statement.
  if grep -rEn "^[[:space:]]*import (SwiftUI|UIKit|SwiftData)" "$APP_SOURCES"; then
    echo "ERROR: TTApplication must not import SwiftUI/UIKit/SwiftData — view models must" \
         "stay testable without a simulator." >&2
    exit 1
  fi
fi

echo "==> Building TravelTribeCore"
swift build --package-path "$CORE"

echo "==> Testing TravelTribeCore"
swift test --package-path "$CORE"

echo "==> Core verified."
