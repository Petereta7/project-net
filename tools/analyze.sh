#!/usr/bin/env bash
# Type-check src/ with luau-lsp using Roblox type definitions and a Rojo sourcemap.
# Used by CI and locally: ./tools/analyze.sh
set -euo pipefail
cd "$(dirname "$0")/.."

LSP_VERSION="$(luau-lsp --version | tr -d '[:space:]')"
DEFS_DIR=".cache/luau-lsp"
DEFS="$DEFS_DIR/globalTypes-$LSP_VERSION.d.luau"

if [ ! -s "$DEFS" ]; then
	mkdir -p "$DEFS_DIR"
	curl -sSfL -o "$DEFS" \
		"https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/$LSP_VERSION/scripts/globalTypes.None.d.luau"
fi

if [ -z "$(find src -name '*.luau' -print -quit)" ]; then
	echo "No .luau files in src/ yet; skipping analysis."
	exit 0
fi

rojo sourcemap default.project.json -o sourcemap.json

luau-lsp analyze \
	--platform=roblox \
	--sourcemap=sourcemap.json \
	--definitions=@roblox="$DEFS" \
	src
