#!/usr/bin/env bash
# Copy the addon into the WoW Forever AddOns folder (Windows path: A:\World of Warcraft\_forever_).
# Usage: scripts/deploy.sh           one-shot copy
#        scripts/deploy.sh --watch   copy again on every change (then /reload in game)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/ProfitPathfinder/"
WOW_DIR="${WOW_DIR:-/mnt/a/World of Warcraft/_forever_}"
DEST="$WOW_DIR/Interface/AddOns/ProfitPathfinder/"

[[ -d "$WOW_DIR/Interface/AddOns" ]] || { echo "AddOns folder not found: $WOW_DIR/Interface/AddOns" >&2; exit 1; }

sync() {
  # --checksum: timestamps on /mnt drives are unreliable.
  rsync -r --delete --checksum --itemize-changes "$SRC" "$DEST" | sed 's/^/  /'
  echo "[$(date +%H:%M:%S)] deployed -> $DEST"
}

sync
[[ "${1:-}" == "--watch" ]] || exit 0

echo "Watching $SRC (Ctrl+C to stop). /reload in game after each deploy."
last=""
while sleep 1; do
  now="$(find "$SRC" -type f -printf '%T@ %p\n' | sort | md5sum)"
  [[ "$now" != "$last" && -n "$last" ]] && sync
  last="$now"
done
