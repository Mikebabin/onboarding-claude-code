#!/bin/bash
# Tests for scripts/drive.mjs and scripts/check_version.sh. Exit 0 means all cases pass.
# Makes no network requests beyond localhost. Runs on the stock macOS bash (3.2).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/verify-tests.XXXXXX")"
pass=0; fail=0; skipped=0
server_pid=""
cleanup() { [ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null; }
trap cleanup EXIT

expect() { # name, wanted exit code, command...
  local name="$1" want="$2"; shift 2
  "$@" >"$WORK/out.txt" 2>&1; local got=$?
  if [ "$got" -eq "$want" ]; then pass=$((pass + 1)); echo "ok    $name"
  else fail=$((fail + 1)); echo "FAIL  $name (exit $got, wanted $want)"; sed 's/^/      /' "$WORK/out.txt" | tail -8; fi
}

# --- check_version.sh, in a throwaway git repository ---------------------------------------
repo="$WORK/repo"; mkdir -p "$repo/src" && cd "$repo" || exit 1
git init -q -b main . && git config user.email t@example.invalid && git config user.name t
printf '{\n  "version": "1.0.0"\n}\n' > package.json; echo "one" > src/a.txt; echo "doc" > README.md
git add -A && git commit -q -m base && git tag base
check="$ROOT/scripts/check_version.sh"

echo "more" >> README.md; git commit -qam "docs only"
expect "version: docs-only change passes" 0 "$check" base
echo "two" >> src/a.txt; git commit -qam "product change"
expect "version: product change without a version fails" 1 "$check" base
git commit -q --allow-empty -m "tidy [no-version]"
expect "version: [no-version] in a message skips" 0 "$check" base
git reset -q --soft HEAD~1 2>/dev/null; git commit -q --allow-empty -m "plain"
printf '{\n  "version": "1.0.1"\n}\n' > package.json; git commit -qam "bump"
expect "version: product change with a version passes" 0 "$check" base
expect "version: an unknown base is an error, not a pass" 2 "$check" no-such-ref
expect "version: WATCH elsewhere sees no product change" 0 env WATCH=lib "$check" base
cd "$ROOT" || exit 1

# --- drive.mjs, against pages served from localhost ----------------------------------------
drive="$ROOT/scripts/drive.mjs"
have_chrome=no
for c in "${CHROME:-}" "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "/Applications/Chromium.app/Contents/MacOS/Chromium" /usr/bin/google-chrome /usr/bin/chromium /usr/bin/chromium-browser; do
  [ -n "$c" ] && [ -x "$c" ] && have_chrome=yes
done
expect "drive: steps refused for a site that is not localhost" 2 node "$drive" --url https://example.invalid/ --steps "$WORK/none.mjs"
if [ "$have_chrome" = no ] || ! command -v python3 >/dev/null; then
  skipped=4; echo "skip  drive: 4 browser cases (needs Chrome and python3)"
else
  site="$WORK/site"; mkdir -p "$site"
  echo '<!doctype html><meta name="viewport" content="width=device-width"><title>Good</title><button id="b" onclick="this.textContent=`clicked`">go</button><p>hello</p>' > "$site/good.html"
  echo '<!doctype html><title>Throws</title><p>hello</p><script>setTimeout(() => { throw new Error("boom") }, 50)</script>' > "$site/throws.html"
  echo '<!doctype html><meta name="viewport" content="width=device-width"><title>Wide</title><div style="width:900px">too wide for a phone</div>' > "$site/wide.html"
  echo 'export default async (page) => { await page.click("#b"); const t = await page.text("#b"); if (t !== "clicked") throw new Error("button said " + t); return { button: t }; };' > "$WORK/steps.mjs"
  port=$((20000 + RANDOM % 20000))
  (cd "$site" && exec python3 -m http.server "$port" --bind 127.0.0.1 >/dev/null 2>&1) & server_pid=$!
  sleep 1
  base="http://127.0.0.1:$port"
  expect "drive: a good page with steps passes" 0 node "$drive" --url "$base/good.html" --out "$WORK/shots" --wait 800 --steps "$WORK/steps.mjs"
  expect "drive: a page that throws fails" 1 node "$drive" --url "$base/throws.html" --out "$WORK/shots" --wait 800
  expect "drive: a page wider than the phone fails" 1 node "$drive" --url "$base/wide.html" --out "$WORK/shots" --wait 800
  expect "drive: a missing page fails" 1 node "$drive" --url "$base/nope.html" --out "$WORK/shots" --wait 800
fi

echo
echo "$pass passed, $fail failed, $skipped skipped"
[ "$fail" -eq 0 ]
