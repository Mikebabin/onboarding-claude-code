#!/usr/bin/env bash
# npm-guard.sh — Claude Code PreToolUse(Bash) hook
# Blocks high-risk npm/npx/pnpm/yarn patterns and pipe-to-shell downloads.
# Exit 2 => Claude is blocked and sees stderr. Exit 0 => allowed.
# Safe on every Bash call: exits 0 immediately for non-package-manager commands.
#
# Matching rule of thumb: block what the command RUNS, not what it MENTIONS.
# Writing docs that describe a global install, or grepping for one, is not an
# install. Every false block costs a wasted round-trip and teaches Claude to
# rephrase its way around the guard, so the patterns below require the risky
# verb to sit in a command position on a sanitized view of the command.
set -euo pipefail

# GUI-launch fix: Claude Desktop started from the Dock inherits launchd's PATH,
# which lacks Homebrew. Without this line, jq/node below silently aren't found.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

INPUT="$(cat)"

# Extract the command. Prefer jq; fall back to node; else grep the raw JSON.
# A parser failure falls back to the raw payload rather than exiting non-zero:
# a "hook error" is worse than either a block or an allow.
if command -v jq >/dev/null 2>&1; then
  CMD="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // ""' 2>/dev/null || printf '%s' "$INPUT")"
elif command -v node >/dev/null 2>&1; then
  CMD="$(printf '%s' "$INPUT" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{process.stdout.write((JSON.parse(s).tool_input||{}).command||"")}catch(e){process.stdout.write("")}})')"
else
  CMD="$INPUT"
fi

block() {
  echo "[npm-guard] BLOCKED: $1" >&2
  echo "[npm-guard] Command: $CMD" >&2
  echo "[npm-guard] If this is intentional, ask Mike or run it yourself in a terminal." >&2
  exit 2
}

# ---------------------------------------------------------------------------
# Sanitize: drop heredoc bodies, which are content being written, not commands
# being run ("cat > README.md <<EOF ... EOF"). Skipped when an interpreter is
# reading the heredoc ("bash <<EOF"), where the body really does execute.
# Matching happens in perl (ships with macOS; see the note in unicode-scan.sh).
# ---------------------------------------------------------------------------
SCAN="$CMD"
if command -v perl >/dev/null 2>&1; then
  SCAN="$(printf '%s' "$CMD" | perl -e '
    my $c = do { local $/; <STDIN> };
    exit 0 unless defined $c;
    unless ($c =~ /\b(?:sh|bash|zsh|ksh|node|python3?|perl|ruby)\b[^\n<]*<</) {
      for (1 .. 8) {
        last unless $c =~ s/<<-?[ \t]*(["\x27]?)([A-Za-z_]\w*)\1([^\n]*)\n.*?^[ \t]*\2[ \t]*$/ $3/ms;
      }
    }
    print $c;
  ' 2>/dev/null || printf '%s' "$CMD")"
fi

# A command position: start of a line, or just after a shell operator, allowing
# for sudo/env-style prefixes. Anything quoted or mid-sentence is prose.
CP='(^|[;&|(`{])[[:space:]]*(([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*|sudo|command|nohup|time)[[:space:]]+)*'

# "bash -c" and eval execute text that lives inside quotes, so for those fall
# back to matching the raw command anywhere — more blocking, never less.
# Tested against the sanitized command and anchored to a command position: a
# heredoc or commit message that merely says "bash -c" isn't running one, and
# must not switch the sanitizing off.
if printf '%s' "$SCAN" | grep -Eq "${CP}((sh|bash|zsh|ksh|node|python3?|perl|ruby)[[:space:]]+-c\b|eval\b)"; then
  SCAN="$CMD"
  CP=''
fi

# General guard (applies to ALL commands): curl/wget piped straight into a shell.
printf '%s' "$SCAN" | grep -Eq "${CP}(curl|wget)[^|]*\|[[:space:]]*(sh|bash|node)\b" \
  && block "pipe-to-shell download. Fetch, inspect, then run."

# An inline registry auth token is a leaked credential wherever it appears —
# checked before the fast exit below, which only looks for package managers.
printf '%s' "$SCAN" | grep -Eq -- '//[^ ]*:_authToken' \
  && block "inline auth token in the command line."

# Fast exit for anything that isn't a package-manager invocation.
printf '%s' "$SCAN" | grep -Eq "${CP}(npm|npx|pnpm|yarn)\b" || exit 0

# 1) Blanket updates pull poisoned releases under caret/tilde ranges.
printf '%s' "$SCAN" | grep -Eq "${CP}(npm (update|up)|pnpm up(date)?|yarn up(grade)?)\b" \
  && block "blanket dependency update. Pin exact versions instead."

# 1b) npm audit fix is a blanket update in disguise: it bumps versions automatically.
printf '%s' "$SCAN" | grep -Eq "${CP}npm audit fix\b" \
  && block "'npm audit fix' auto-bumps versions. Run 'npm audit' to review, then pin fixes explicitly."

# 2) Global installs broaden blast radius and bypass project lockfiles.
#    [^;&|]* keeps the match inside one command segment, so a '-g' flag on a
#    later chained command isn't attributed to the install.
printf '%s' "$SCAN" | grep -Eq "${CP}(npm (i|install|add) +[^;&|]*(-g|--global)\b|npm (i|install|add) +-[a-zA-Z]*g\b|pnpm add +[^;&|]*-g\b|yarn global add\b)" \
  && block "global install. Install into the project with a pinned version."

# 3) Custom/alternate registries are a registry-swap / typosquat vector.
printf '%s' "$SCAN" | grep -Eq "${CP}(npm|npx|pnpm|yarn)[^;&|]*(--registry(=| )|set +registry)" \
  && block "custom registry. Use the default registry."

# 4) Re-enabling install scripts inline defeats the .npmrc protection.
printf '%s' "$SCAN" | grep -Eq "${CP}(npm|npx|pnpm|yarn)[^;&|]*(--ignore-scripts=false|--foreground-scripts|--unsafe-perm)" \
  && block "command re-enables install scripts. Allow them via a project .npmrc instead."

exit 0
