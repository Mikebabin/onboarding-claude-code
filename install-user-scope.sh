#!/usr/bin/env bash
# install-user-scope.sh — install the safety hooks at USER scope (~/.claude/).
#
#   ./install-user-scope.sh          # install or update
#   ./install-user-scope.sh --check  # report what's installed, change nothing
#
# Project scope (.claude/ committed in a repo) guards that one repo and travels
# with it on clone. User scope guards EVERY Claude Code session on this machine,
# including scratch directories and repos that were never set up. They stack;
# most people want both. See README.md for the trade-off table.
#
# Safe to re-run: it backs up an existing settings.json and merges the hooks
# block in rather than overwriting your other settings.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)/hooks"
DEST="$HOME/.claude"
STAMP="$(date +%Y%m%d-%H%M%S)"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

command -v jq >/dev/null 2>&1 || { echo "jq is required: brew install jq" >&2; exit 1; }
[ -d "$SRC" ] || { echo "No hooks/ directory next to this script" >&2; exit 1; }

if [ "$CHECK_ONLY" = "1" ]; then
  echo "User-scope install at $DEST"
  for f in npm-guard.sh secret-scan.sh unicode-scan.sh; do
    if [ ! -f "$DEST/hooks/$f" ]; then
      printf '  %-16s not installed\n' "$f"
    elif diff -q "$SRC/$f" "$DEST/hooks/$f" >/dev/null 2>&1; then
      printf '  %-16s current\n' "$f"
    else
      printf '  %-16s OUTDATED — re-run without --check\n' "$f"
    fi
  done
  if [ -f "$DEST/settings.json" ]; then
    echo "  wiring:"
    jq -r '(.hooks // {}) | to_entries[] | .key as $e | .value[] | (.matcher // "(all)") as $m | .hooks[] | "    \($e) matcher=\($m) -> \(.command)"' "$DEST/settings.json" 2>/dev/null \
      || echo "    settings.json is not valid JSON"
  else
    echo "  no ~/.claude/settings.json"
  fi
  exit 0
fi

mkdir -p "$DEST/hooks"
for f in npm-guard.sh secret-scan.sh unicode-scan.sh; do
  [ -f "$SRC/$f" ] || { echo "Missing $SRC/$f" >&2; exit 1; }
  if [ -f "$DEST/hooks/$f" ] && ! diff -q "$SRC/$f" "$DEST/hooks/$f" >/dev/null; then
    cp "$DEST/hooks/$f" "$DEST/hooks/$f.bak-$STAMP"
    echo "  backed up existing $f -> $f.bak-$STAMP"
  fi
  cp "$SRC/$f" "$DEST/hooks/$f"
  chmod +x "$DEST/hooks/$f"
  echo "  installed $f"
done

# Absolute paths: ${CLAUDE_PROJECT_DIR} is a project-scope idea and would point
# at whatever directory the session opened. $HOME is expanded here, at install
# time, so the committed value is correct for this user on this machine.
WIRING="$(jq -n --arg h "$DEST/hooks" '{
  hooks: {
    PreToolUse: [
      { matcher: "Bash", hooks: [
          { type: "command", command: ($h + "/npm-guard.sh"),   statusMessage: "Checking command safety..." },
          { type: "command", command: ($h + "/secret-scan.sh"), statusMessage: "Scanning for secrets..." }
      ] },
      { matcher: "Read|Edit|Write|Grep|Glob", hooks: [
          { type: "command", command: ($h + "/secret-scan.sh"), statusMessage: "Scanning for sensitive files..." }
      ] }
    ],
    SessionStart: [
      { hooks: [
          { type: "command", command: ($h + "/unicode-scan.sh"), timeout: 10, statusMessage: "Running security scan..." }
      ] }
    ]
  }
}')"

if [ -f "$DEST/settings.json" ]; then
  jq -e . "$DEST/settings.json" >/dev/null 2>&1 || {
    echo "~/.claude/settings.json is not valid JSON — fix it first, nothing was changed." >&2
    exit 1
  }
  cp "$DEST/settings.json" "$DEST/settings.json.bak-$STAMP"
  echo "  backed up settings.json -> settings.json.bak-$STAMP"
  # The hooks block is replaced wholesale; every other setting is preserved.
  printf '%s' "$WIRING" | jq -s '.[0] * .[1]' "$DEST/settings.json" - > "$DEST/settings.json.tmp"
  mv "$DEST/settings.json.tmp" "$DEST/settings.json"
else
  printf '%s\n' "$WIRING" > "$DEST/settings.json"
fi
echo "  wired ~/.claude/settings.json"

echo
echo "Done. Verify in a NEW Claude Code session:"
echo "  1. /hooks   — four entries, source 'User'"
echo "  2. Ask Claude to read a .env file — it should be blocked"
