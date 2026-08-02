#!/bin/zsh
set -euo pipefail

preview_root="$(cd "$(dirname "$0")/.." && pwd)"
app_path="$preview_root/.preview/StockAssistantPlanPreview.app"
binary_path="$preview_root/.build/arm64-apple-macosx/debug/StockAssistant"

if [[ ! -x "$binary_path" ]]; then
  swift build --product StockAssistant
fi
mkdir -p "$app_path/Contents/MacOS"
cp "$preview_root/Preview/Info.plist" "$app_path/Contents/Info.plist"
cp "$binary_path" "$app_path/Contents/MacOS/StockAssistant"
open -n "$app_path"
