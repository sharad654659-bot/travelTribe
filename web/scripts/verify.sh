#!/usr/bin/env bash
#
# Fast verification loop for the web port: type-checks the whole project, guards the
# core's purity (no React/DOM/persistence-layer imports below src/core), and runs the
# Vitest suite for the pure business logic. Mirrors ../../scripts/verify.sh's role for
# the Swift core — same idea, same guarantee, different toolchain.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CORE="$ROOT/src/core"

echo "==> Guarding core/ purity"
if grep -rEn "from ['\"](react|react-dom|dexie|dexie-react-hooks)" "$CORE" \
  || grep -rEn "from ['\"].*/(data|viewmodels|features|design-system)/" "$CORE"; then
  echo "ERROR: src/core must not import React, ReactDOM, Dexie, or anything from" \
       "data/app/features/design-system — it must stay testable in plain Node." >&2
  exit 1
fi

echo "==> Type-checking"
(cd "$ROOT" && npx tsc --noEmit)

echo "==> Testing core"
(cd "$ROOT" && npx vitest run src/core)

echo "==> Web core verified."
