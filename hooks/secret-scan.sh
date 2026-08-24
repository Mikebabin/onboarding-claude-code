#!/usr/bin/env bash
# secret-scan.sh — Claude Code PreToolUse hook (register on BOTH matchers):
#   matcher "Bash":            scans commands for token literals and credential-file access
#   matcher "Read|Edit|Write|Grep|Glob": scans file paths for credential/secret files
# One script handles both by checking which field is present in the input.
# Exit 2 => blocked; Exit 0 => allowed.
#
# Two design rules, learned the hard way:
#   1. Match credential PATHS, not command names. An allowlist of readers
#      (cat/head/tail/...) blocks the obvious ways in and waves through sed,
#      rg, python, and grep — which teaches Claude to rephrase past the guard.
#   2. Anchor patterns to filenames. A bare substring like "credentials" blocks
#      src/auth/credentials.ts, and every false block is a wasted round-trip.
set -euo pipefail

# GUI-launch fix: Homebrew isn't on launchd's PATH when Claude Desktop starts from the Dock.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

INPUT="$(cat)"

# A parser failure falls back to the raw payload rather than exiting non-zero:
# a "hook error" is worse than either a block or an allow.
#
# Three path-ish fields, because three tools name files differently:
#   file_path — Read, Edit, Write
#   path      — Grep, Glob (the directory or file being searched)
#   glob      — Grep, Glob (the pattern being matched)
FIELDS=""
if command -v jq >/dev/null 2>&1; then
  CMD="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // ""' 2>/dev/null || printf '%s' "$INPUT")"
  FIELDS="$(printf '%s' "$INPUT" | jq -r '[.tool_input.file_path // "", .tool_input.path // "", .tool_input.glob // ""] | join("\u001f")' 2>/dev/null || printf '')"
elif command -v node >/dev/null 2>&1; then
  CMD="$(printf '%s' "$INPUT" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{process.stdout.write((JSON.parse(s).tool_input||{}).command||"")}catch(e){process.stdout.write("")}})')"
  FIELDS="$(printf '%s' "$INPUT" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const t=(JSON.parse(s).tool_input||{});process.stdout.write([t.file_path||"",t.path||"",t.glob||""].join("\u001f"))}catch(e){process.stdout.write("")}})')"
else
  # No JSON parser: scan the whole payload rather than nothing. Coarse, but it
  # still catches credential paths and token literals in the raw input.
  CMD="$INPUT"
fi

IFS="$(printf '\037')" read -r FILE_PATH SEARCH_PATH SEARCH_GLOB <<EOF
$FIELDS
EOF
FILE_PATH="${FILE_PATH:-}"; SEARCH_PATH="${SEARCH_PATH:-}"; SEARCH_GLOB="${SEARCH_GLOB:-}"

block() {
  echo "[secret-scan] BLOCKED: $1" >&2
  exit 2
}

# Filenames that hold credentials, anchored so ordinary source and docs pass.
SECRET_PATH_RE='(^|/)\.env(\.[A-Za-z0-9_-]+)?$'
SECRET_PATH_RE="$SECRET_PATH_RE"'|/\.(ssh|aws|kube|gnupg|gcloud|docker)/'
SECRET_PATH_RE="$SECRET_PATH_RE"'|(^|/)(\.npmrc|\.netrc|\.pgpass|\.git-credentials)$'
SECRET_PATH_RE="$SECRET_PATH_RE"'|(^|/)(id_rsa|id_dsa|id_ecdsa|id_ed25519)$'
SECRET_PATH_RE="$SECRET_PATH_RE"'|(^|/)[A-Za-z0-9_-]*credentials(\.(json|yaml|yml|ini|cfg))?$'
SECRET_PATH_RE="$SECRET_PATH_RE"'|(^|/)([A-Za-z0-9._-]*[-_.])?tokens?$'
SECRET_PATH_RE="$SECRET_PATH_RE"'|\.(pem|p12|pfx|jks|keystore|asc|gpg)$'

# ---- File-tool guard (Read/Edit/Write/Grep/Glob): block credential paths ----
check_path() {
  [ -n "$1" ] || return 0
  local p="${1/#\~/$HOME}"
  case "$p" in
    # Conventional stand-ins hold no secrets — .env.example is meant to be read.
    *.example|*.sample|*.template|*.dist) return 0 ;;
  esac
  if printf '%s' "$p" | grep -Eq "$SECRET_PATH_RE"; then
    block "'$1' looks like a credential/secret file. If access is genuinely needed, ask Mike — don't work around this."
  fi
}

check_path "$FILE_PATH"
check_path "$SEARCH_PATH"

# A glob is a pattern, not a path, so it's matched loosely: anything explicitly
# reaching for credential files is deliberate. Note this guards a Grep that
# NAMES a credential file; it can't stop a broad content search that happens to
# surface one. Don't treat searching as safe just because this hook is here.
if [ -n "$SEARCH_GLOB" ]; then
  case "$SEARCH_GLOB" in
    *.example|*.sample|*.template|*.dist) ;;
    *)
      if printf '%s' "$SEARCH_GLOB" | grep -Eq '\.env|\.npmrc|\.netrc|\.pgpass|id_rsa|id_ed25519|credentials|\.(pem|p12|pfx|jks|keystore|asc|gpg)'; then
        block "the glob '$SEARCH_GLOB' targets credential files."
      fi
      ;;
  esac
fi

# ---- Bash guard: token literals and credential-file access via commands ----
if [ -n "$CMD" ]; then
  # Token literals: always scanned raw — a leaked key is a leaked key.
  printf '%s' "$CMD" | grep -Eq '(ghp_|gho_|ghu_|ghs_|github_pat_)[A-Za-z0-9_]{20,}' \
    && block "GitHub token literal in command. Use a credential helper / env var."
  printf '%s' "$CMD" | grep -Eq 'npm_[A-Za-z0-9]{36,}' \
    && block "npm token literal in command."
  printf '%s' "$CMD" | grep -Eq 'AKIA[0-9A-Z]{16}|aws_secret_access_key' \
    && block "AWS credential literal in command."
  printf '%s' "$CMD" | grep -Eq 'sk-(ant-)?[A-Za-z0-9_-]{20,}' \
    && block "API key literal in command."

  # Credential paths, matched regardless of which tool does the reading.
  # perl (ships with macOS) does the matching so the sanitizing passes below can
  # use lookarounds; see the note in unicode-scan.sh about bash 3.2.
  if command -v perl >/dev/null 2>&1; then
    REASON="$(printf '%s' "$CMD" | perl -e '
      my $c = do { local $/; <STDIN> };
      exit 0 unless defined $c && length $c;

      my $raw = $c;

      # A heredoc body is content being written, not a path being read — unless
      # an interpreter is reading the heredoc, where the body really does run.
      unless ($c =~ /\b(?:sh|bash|zsh|ksh|node|python3?|perl|ruby)\b[^\n<]*<</) {
        for (1 .. 8) {
          last unless $c =~ s/<<-?[ \t]*(["\x27]?)([A-Za-z_]\w*)\1([^\n]*)\n.*?^[ \t]*\2[ \t]*$/ $3/ms;
        }
      }

      # "bash -c" and eval execute text that lives inside quotes, so those get
      # scanned raw. Anchored to a command position on the heredoc-stripped
      # text: a commit message that merely says "bash -c" is not running one,
      # and must not switch the sanitizing off.
      my $interp = ($c =~ /(?:^|[;&|(]\s*)(?:sudo\s+)?(?:sh|bash|zsh|ksh|node|python3?|perl|ruby)\s+-c\b/
                    or $c =~ /(?:^|[;&|(]\s*)eval\b/);

      if ($interp) {
        $c = $raw;
      } elsif ($c =~ /(?:^|[;&|(]\s*)(?:sudo\s+)?(?:grep|egrep|fgrep|rg|ag|ack|git|echo|printf)\b/) {
        # Search tools and git take text arguments: their quoted strings are
        # patterns and commit messages, not filenames.
        $c =~ s/"[^"]*"//g;
        $c =~ s/\x27[^\x27]*\x27//g;
      }

      # An existence test reads no content, so "[ -f .env ]" is not an access.
      # A chained "[ -f .env ] && cat .env" still matches on the second half.
      $c =~ s/\[\[?\s+-[a-zA-Z]+\s+[^\]\s]+\s+\]\]?//g;
      $c =~ s/\btest\s+-[a-zA-Z]+\s+\S+//g;

      # Conventional stand-ins hold no secrets.
      $c =~ s/\.(?:env|npmrc|netrc)\.(?:example|sample|template|dist)\b//g;

      my $names = qr/\.env(?:\.[A-Za-z0-9_-]+)?|\.npmrc|\.netrc|\.pgpass|\.git-credentials
                    |id_rsa|id_dsa|id_ecdsa|id_ed25519
                    |[A-Za-z0-9_-]*credentials(?:\.(?:json|yaml|yml|ini|cfg))?
                    |[A-Za-z0-9._-]*[-_.]tokens?/x;
      # The path prefix allows $VAR / ${VAR} so "$HOME/.env" is still a match.
      my $pre  = qr{(?:^|[\s"\x27`=(:,])(?:[~.]?[A-Za-z0-9_./\$\{\}-]*/)?};
      my $post = qr{(?=[\s"\x27`;|&),]|$)};

      if ($c =~ /$pre($names)$post/) {
        print "command reads or writes \x27$1\x27, which holds credentials.";
        exit 0;
      }
      if ($c =~ m{(?:^|[\s"\x27=(])~?[A-Za-z0-9_./-]*\.(ssh|aws|kube|gnupg|gcloud)(?:/|(?=[\s"\x27;|&)]|$))}) {
        print "command touches the .$1 directory, which holds credentials.";
        exit 0;
      }
    ' 2>/dev/null || true)"
    [ -n "$REASON" ] && block "$REASON Claude should never need credentials to write code — ask Mike rather than rephrasing the command."
  else
    # perl missing (shouldn't happen on macOS): fall back to a coarse check.
    printf '%s' "$CMD" | grep -Eq '(cat|less|head|tail|sed|awk|grep|rg|cp|scp|curl|nc|python3?|node)[^|;&]*(\.npmrc|\.env|\.aws/credentials|id_rsa|\.ssh/)' \
      && block "command touches a credential file. Confirm this is intended."
  fi
fi

exit 0
