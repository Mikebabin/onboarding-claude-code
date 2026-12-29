# Integrating Safety Hooks into Your Shared Repository

This document walks you through adding the three safety hooks and project settings to your repository so the new collaborator gets them automatically on clone.

**This covers one repo.** Project-scope hooks guard the repo they're committed in and nothing else — not the collaborator's other projects, not a scratch folder, not their home directory. For blanket coverage they also run `./install-user-scope.sh`, which is Step 5 of `SETUP-CHECKLIST.md`. Do both: project scope guarantees the shared repo is guarded for everyone who clones it and versions the hooks with the code; user scope covers everywhere else. Don't treat either as a substitute for the other.

---

## What You're Adding

**To the repo:**
- `.claude/hooks/npm-guard.sh` — blocks risky npm operations
- `.claude/hooks/secret-scan.sh` — blocks reads of `.env`, credentials, SSH keys
- `.claude/hooks/unicode-scan.sh` — detects hidden Unicode tricks at session start
- `.claude/settings.json` — hook wiring + learning-mode permission config
- `.npmrc` — npm security settings (exact versions, no build scripts, minimum age)
- `CLAUDE.md` — tells Claude the guard rules up front, so it doesn't learn them by
  tripping them (every blocked call is a wasted round-trip)

**Collaborator installs once:**
- Claude Desktop
- Superpowers plugin (via `/plugin` commands)
- The hooks at user scope, via `./install-user-scope.sh` -- covers their sessions outside this repo

---

## Step 1: Create the .claude Directory Structure

```bash
mkdir -p .claude/hooks
```

---

## Step 2: Copy the Hook Scripts

Copy each script from this onboarding repo into `.claude/hooks/` in your repo:

```bash
cp hooks/npm-guard.sh <project>/.claude/hooks/npm-guard.sh
cp hooks/secret-scan.sh <project>/.claude/hooks/secret-scan.sh
cp hooks/unicode-scan.sh <project>/.claude/hooks/unicode-scan.sh
```

Make them executable:

```bash
chmod +x .claude/hooks/*.sh
```

Verify:

```bash
ls -la .claude/hooks/
# Should show three executable .sh files with the +x bit set
```

---

## Step 3: Copy the Settings File

The template is named `claude-settings.json` (no leading dot) so it stays visible in Finder and GitHub. Rename it on copy:

```bash
cp claude-settings.json <project>/.claude/settings.json
```

---

## Step 4: Copy the npm Config

The npm config is in `npmrc.template` because some setups already have `.npmrc`. Review what you have (if anything):

```bash
cat .npmrc 2>/dev/null || echo "No .npmrc present"
```

**If you have no `.npmrc`:**

```bash
cp npmrc.template <project>/.npmrc
```

**If you already have `.npmrc`:**

Open it, and add these lines if they're not already there:

```
ignore-scripts=true
save-exact=true
min-release-age=3
```

(The other lines in the template are helpful but optional.)

---

## Step 5: Copy the CLAUDE.md Template

```bash
cp CLAUDE.md.template <project>/CLAUDE.md
```

Then edit the "Project specifics" section at the bottom — build/test/lint commands
and anything Claude can't infer from the code in a few seconds. Leave the guard
section alone; it's what keeps Claude from discovering the rules the expensive way.

**If the project already has a `CLAUDE.md`,** paste the "Safety guards" section into
it rather than overwriting.

Why this matters: a hook block costs a full round-trip — the tool call, the hook's
stderr, and Claude re-planning — and it usually takes two or three tries before it
finds the sanctioned path. Stating the rules costs a few hundred tokens once per
session and skips all of that.

Keep it short for the same reason. `CLAUDE.md` loads into *every* session, so
anything in it is paid for on every turn.

---

## Step 5b (optional, recommended): Add a Verification Skill

The hooks keep Claude from doing damage; a verification skill makes it prove its work
before it says "done". See [VERIFICATION.md](./VERIFICATION.md). Short version:

```bash
mkdir -p <project>/.claude/skills/verify <project>/scripts
cp skills/verify/SKILL.md.template <project>/.claude/skills/verify/SKILL.md
cp scripts/drive.mjs scripts/check_version.sh <project>/scripts/
```

Then have Claude fill in the skill for the project, and read the feature map yourself.

---

## Step 6: Commit and Push

```bash
git add .claude/
git add .npmrc CLAUDE.md
git commit -m "chore: add safety hooks and learning-mode Claude Code config"
git push origin main
```

---

## Step 7: Verify the Collaborator Can Use It

Have them run the onboarding checklist from `SETUP-CHECKLIST.md` (in the onboarding repo). The key verification steps are:

1. Clone the repo
2. Launch Claude Desktop, open the folder
3. Type `/hooks` — should show four `Project` registrations (npm-guard on Bash, secret-scan on both Bash and Read|Edit|Write|Grep|Glob, unicode-scan on SessionStart)
4. Deliberately trigger each hook to confirm it blocks

They should see the four `Project` registrations from this repo plus four `User` ones from the checklist's Step 5 install. Both firing is correct. If the `Project` ones are missing, the clone didn't bring them -- check that `.claude/` was committed.

---

## Troubleshooting for You

### "The scripts don't have the execute bit"

If you commit them without `chmod +x`, git won't preserve the executable bit. Fix:

```bash
chmod +x .claude/hooks/*.sh
git update-index --chmod=+x .claude/hooks/*.sh
git commit -m "fix: set executable bit on hook scripts"
```

### "The hooks show as User as well as Project"

Correct, and intended — `User` is the user-scope install from Step 5 of the checklist, which covers their work outside this repo. The two scopes stack: both fire, and either can block. Don't have them clear the user-scope settings to "clean up" the list; that's the copy protecting everything that isn't this repo.

### "The hooks show as User only"

The project copy isn't being found. Check `.claude/hooks/` actually exists in the clone and that `.claude/settings.json` was committed. They're still guarded meanwhile, so this is a fix-at-leisure problem, not a stop-work one.

### "The hooks aren't running at all"

First check they're registered — `/hooks` should list four `Project` entries, plus four `User` ones if they've done the checklist's Step 5. If they are registered but nothing fires, it's usually the JSON parser.

The scripts don't hardcode a path to `jq`; they prepend `/opt/homebrew/bin` and `/usr/local/bin` to `PATH` (Dock-launched apps inherit launchd's PATH, which has neither) and then look for `jq`, falling back to `node`, and finally to scanning the raw payload. So a `jq` in a third location — MacPorts' `/opt/local/bin`, say — doesn't break them, it just degrades to the coarser path. Simplest fix:

```bash
brew install jq
which jq
# Should print /opt/homebrew/bin/jq
```

Then have them fully quit Claude Desktop (⌘Q) and relaunch — a new session isn't enough to pick up a PATH change.

`perl` is the other dependency, used for pattern matching. It ships with macOS at `/usr/bin/perl`; there's nothing to install and nothing to configure.

---

## What Each Hook Does (For Your Reference)

This list is the contract — if you change a script, change this too.

**npm-guard.sh** (PreToolUse, `Bash`) blocks:
- Global installs — `npm i -g`, `pnpm add -g`, `yarn global add`
- Blanket updates — `npm update`/`up`, `pnpm update`, `yarn upgrade`
- `npm audit fix` (a blanket update in disguise — it auto-bumps versions)
- Alternate registries — `--registry=`, `npm config set registry`
- Inline `_authToken` in a command line
- Re-enabling install scripts — `--ignore-scripts=false`, `--foreground-scripts`, `--unsafe-perm`
- Pipe-to-shell downloads — `curl`/`wget` piped into `sh`/`bash`/`node`

It does **not** block `npm install <pkg>`, `npm ci`, `npm run`, `npx`, or `npm audit`.

**secret-scan.sh** (PreToolUse, on `Bash` *and* `Read|Edit|Write|Grep|Glob`) blocks:
- File paths that name credentials: `.env*`, `.npmrc`, `.netrc`, `.pgpass`,
  `.git-credentials`, `id_rsa`/`id_ed25519`, `credentials[.json]`, `*-token`,
  and `.pem`/`.p12`/`.pfx`/`.jks`/`.keystore`/`.asc`/`.gpg`
- Anything under `~/.ssh/`, `~/.aws/`, `~/.kube/`, `~/.gnupg/`, `~/.gcloud/`, `~/.docker/`
- Commands that read those paths **with any tool** — `sed`, `rg`, `grep`, `python`,
  and `node` are matched the same as `cat`, so rephrasing isn't a way around it
- Token literals in a command line (GitHub, npm, AWS, `sk-`-style API keys)
- A `Grep`/`Glob` aimed at a credential file, by `path` or by `glob` pattern

One honest limit: it can stop a search that *names* a credential file, but not a
broad content search that happens to surface one — `Grep` for `API_KEY` across a
repo will still return whatever is in an untracked `.env`. Searching is not made
safe by this hook.

It deliberately allows `.env.example` and `*.template`/`*.sample`/`*.dist`, source
files that merely *contain* the word (`src/auth/credentials.ts`), and searching for
the string `.env` in docs.

**unicode-scan.sh** (SessionStart):
- Scans up to 100 non-hidden files for zero-width characters, Private Use Area
  code points, and bi-directional overrides
- Reports to Claude as a warning — never blocks
- Catches supply-chain tricks where code reads differently to a human and a compiler

### Testing a hook after you edit it

```bash
./tests/hook-tests.sh                                 # the copies in this repo
HOOKS=~/.claude/hooks ./tests/hook-tests.sh           # your installed copies
HOOKS=<project>/.claude/hooks ./tests/hook-tests.sh   # a project's copies
```

Exit 0 means all cases pass. The suite covers both directions, and the direction
that's easy to forget is the second one: every "must ALLOW" case is something a
guard blocked by mistake at some point. A false block costs a wasted round-trip and
teaches Claude to rephrase its way past the rule, so loosening a pattern needs the
same care as tightening one.

### A note on matching

`npm-guard` and `secret-scan` match against a *sanitized* view of the command:
heredoc bodies are dropped, and quoted arguments to search tools (`grep`, `rg`,
`git`, `echo`) are ignored. Writing documentation that describes a global install,
or grepping for one, is not running one — and a guard that can't tell the
difference just teaches Claude to rephrase past it. Commands that hand text to an
interpreter (`bash -c`, `eval`) skip the sanitizing and are matched raw.

The matching runs in `perl`, which ships with macOS at `/usr/bin/perl` — nothing to
install. See the note at the top of `unicode-scan.sh` for why not bash.

---

## Optional: Relaxing the Guards for Specific Cases

Once the collaborator is comfortable, if a legitimate use case hits a guard, you can:

1. **Temporarily disable all hooks:** In `.claude/settings.json`, add `"disableAllHooks": true` at the top level. They can also do this locally in `~/.claude/settings.json`, but tell them to undo it afterward.

2. **Whitelist a specific npm verb:** Edit `.claude/hooks/npm-guard.sh` and add an exception. For example, if you use Husky (which needs post-install scripts), add this just below the `CP=` definition, before the numbered rules:

   ```bash
   # Husky needs its post-install script to register git hooks.
   printf '%s' "$SCAN" | grep -Eq 'husky' && exit 0
   ```

   `$SCAN` is the sanitized command; `$CMD` is the raw one. Then commit the change so they get it too — and add a line to `CLAUDE.md` saying the exception exists, otherwise Claude won't know it's allowed to use it.

3. **Approve builds with `npm rebuild`:** Document in CLAUDE.md that native modules require `npm rebuild <package>` after a normal install. This is the sanctioned path and doesn't disable the guard.

---

## Next Steps

1. Do Steps 1–6 above in your repo
2. Give the collaborator `SETUP-CHECKLIST.md` (in the onboarding repo)
3. Have them follow it start-to-finish
4. Spot-check their first session: ask them to screenshot `/hooks` output

You're done when they can start a session, all three hooks show as `Project`, and they've deliberately triggered at least one to see the block message.
