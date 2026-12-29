# Claude Code Desktop Setup — New Collaborator Onboarding

This checklist takes you from a fresh Mac to a working, safety-hardened Claude Code environment. Each step says **what happens** and **why it matters** — you should never be typing something you don't understand.

Budget ~30–45 minutes. If any step fails, stop and send Mike the exact output — don't improvise around it.

---

## Step 0: Get This Repo

**What:** Clone the onboarding repo so you have these docs locally.
**Why:** You'll want the checklist and reference files next to you while you work, and Claude can read them too.

```bash
git clone https://github.com/Mikebabin/onboarding-claude-code.git
cd onboarding-claude-code
```

(Repo URL may differ — use whatever link Mike sent you.)

> **If this errors with `xcode-select: note: no developer tools were found`** (or a dialog pops up offering to install tools): that's normal on a fresh Mac. `git` isn't actually installed yet — macOS ships a stub that offers to install the **Xcode Command Line Tools** the first time you use it. Run:
>
> ```bash
> xcode-select --install
> ```
>
> Click **Install** in the dialog (takes ~5 minutes; no Apple ID needed — it's the command-line tools, not full Xcode). Then re-run the `git clone`.
>
> **Heads up:** after "Install requested," the dialog often opens *behind* your other windows — if nothing seems to happen, minimize or move your windows and look for it before assuming it failed. (More fallbacks in Troubleshooting if it genuinely never appears.)

---

## Step 1: Machine Prerequisites

**What:** Verify Homebrew, install `jq`, verify Node and npm versions.
**Why:** The safety hooks are shell scripts that parse JSON — they need `jq` (or `node` as a fallback) to read what Claude is about to do. And one of the npm protections (`min-release-age`) only exists in newer npm; on older versions it's *silently ignored*, which is worse than an error.

Run these in Terminal:

```bash
# 1. Verify Homebrew is installed and at /opt/homebrew
which brew
# Expected: /opt/homebrew/bin/brew

# 2. Install jq (the hooks use it to parse Claude's tool calls)
brew install jq

# 3. Verify Node.js and npm versions
node -v  # should be v18+
npm -v   # must be >= 11.10.0 — older versions silently ignore min-release-age
```

**If `which brew` prints nothing,** Homebrew isn't installed. Install it yourself, in Terminal, using the command on the front page of https://brew.sh (it also installs the Xcode Command Line Tools if Step 0 didn't already). It asks for your Mac login password — that's expected.

When the installer finishes, **it prints a "Next steps" section — do it.** Homebrew installs to `/opt/homebrew` but isn't on your PATH until you run the two lines it shows:

```bash
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
eval "$(/opt/homebrew/bin/brew shellenv)"
```

Skipping this is the #1 reason `which brew` still prints nothing after a successful install. After running them, `which brew` should print `/opt/homebrew/bin/brew`.

One important habit note: the brew.sh install command is a `curl | bash` — the exact pattern the safety hooks *block Claude from running*. That's not a contradiction: the rule is that piping the internet straight into a shell is only acceptable when a human deliberately does it from a trusted source, never when an AI agent does it mid-task. So run it by hand, don't ask Claude to.

**If `node` isn't found,** install it after Homebrew: `brew install node`.

If npm is too old:

```bash
npm install -g npm@latest
```

**If any of these fail,** stop and send Mike the output. The hooks won't work safely without them.

---

## Step 2: Clone the Project Repository

**What:** Clone the repo you'll actually work in (Mike will give you the name — it's a different repo from this onboarding one).
**Why:** Part of the safety configuration lives *inside the project repo* — a committed `.claude/` directory with the hooks and settings, plus a hardened `.npmrc`. Cloning it is what turns the guards on for this repo; there's nothing to copy or configure by hand. (It covers only this repo, which is why Step 5 installs a second copy that covers everything else.)

```bash
git clone https://github.com/Mikebabin/<project-repo>.git
cd <project-repo>
```

The onboarding repo from Step 0 is just documentation and reference copies.

---

## Step 3: Install Claude Desktop + Claude Code

**What:** Install the app you'll be working in.
**Why:** Claude Code is the agent; everything else in this checklist exists to make it safe and productive.

1. Download **Claude Desktop** from https://claude.ai/download
2. Install to Applications
3. Launch it from Applications (not Terminal — this is how it'll normally run, and it matters: the hooks are written to survive the different environment a Dock-launched app gets)
4. When it opens, click the **Code** tab at the bottom

Claude Code activates on first launch. Takes ~30 seconds.

**Two things to keep straight:**

- **Claude Desktop is two products in one window.** The regular chat tab is ordinary Claude — it has *none* of the safety layer in this checklist. Everything here (hooks, plan mode, npm hardening) exists only inside **Claude Code** sessions, i.e. the Code tab. Do project work in the Code tab, not the chat tab.
- **The desktop app isn't the only way in.** The `claude` CLI in Terminal and the VS Code/JetBrains extensions are the same engine — they read the same project `.claude/` directory and the same per-machine config, so the guards fire identically in all of them. This checklist assumes the desktop app because it's the easiest start; switch surfaces later without redoing anything. (One exception: web sessions at claude.ai/code run in a cloud environment — the project's committed hooks still apply there, but machine-level pieces like the Superpowers plugin don't follow. Stick to your Mac while onboarding.)

---

## Step 4: Install the Superpowers Plugin (One Time)

**What:** Add a plugin that gives Claude structured development skills.
**Why:** Out of the box, Claude Code will happily jump straight to writing code. Superpowers teaches it disciplined workflows — brainstorm before building, test-driven development, systematic debugging, code review. You'll see it announce "Using [skill]..." in sessions; that's this.

In a Claude Code session, run:

```
/plugin install superpowers@claude-plugins-official
```

This installs from Anthropic's official plugin marketplace (built in — no `/plugin marketplace add` step needed). Verify with `/plugins` — it should show as installed and active. You only do this once; it applies to all projects.

> **Note:** Older versions of this guide installed from the third-party `obra/superpowers-marketplace`. Use the official marketplace instead — same plugin, first-party source. If you already installed the obra copy, disable it in `/plugins` so you don't have two.

### How much process to use (token efficiency)

Superpowers includes two ways to execute an implementation plan, and they differ a lot in cost:

- **Inline (default):** Claude executes the plan itself in one session, then runs a single code review at the end. Use this for most plans — anything under ~8 tasks, tightly coupled changes, or work in one subsystem. One shared context means files are read once and cached; this is the token-efficient path, and current models (Opus/Fable) hold enough context to do it well.
- **Subagent-driven development (SDD):** Claude dispatches a fresh implementer *and* reviewer agent per task, plus a final whole-branch review. Each agent re-reads everything from scratch, so a 6-task plan can spawn 15–20 fresh contexts. Reserve it for large plans (8+ independent tasks) or risky work where independent per-task review is the point — tag those requests `[heavy-review]`.

Either way, keep the end-of-branch review — it's the cheap part of the process that catches most of what review catches.

### How much testing to require

Left alone, Superpowers treats test-driven development as mandatory for every change: a failing test first, even for a config edit or a data update, plus repeated full test-suite runs across a plan. Its skills say plainly that "too simple to test" is not an excuse, and the few exceptions (prototypes, generated code, config files) require Claude to ask you first.

Your instructions outrank the plugin's skills, so the opt-out lives in `CLAUDE.md`. The template in this repo (`CLAUDE.md.template`) carries a **Testing and review policy** section that:

- makes TDD opt-in — tasks you tag `[tdd-strict]`, bug fixes (failing reproduction first), and crisp-spec logic like parsers, calculations and state machines;
- has plans list acceptance criteria instead of test-first steps for everything else, with tests written alongside or after the code;
- exempts config, data, docs and generated files from tests (verify by running or loading them);
- runs only a task's own tests per task, and the full suite once before the final review and once on the merged result;
- skips brainstorming and code review for single-file changes under ~30 lines;
- keeps one rule untouched: no "it works" claim without fresh evidence.
- has Claude follow the project's verification skill, if there is one, before saying a change works;
- asks for one fresh reviewer agent before a multi-file change is merged;
- turns a correction made twice into a failing check instead of another written rule.

The last three are about not being the person who checks everything by hand. [docs/VERIFICATION.md](./docs/VERIFICATION.md) explains the idea and how to set up a verification skill in a project; it's worth doing once you're comfortable with the basics.

Put the section in a project's `CLAUDE.md` to cover that project, or in `~/.claude/CLAUDE.md` to cover everything you do. Don't edit the plugin's own files — updates overwrite them.

---

## Step 5: Install the Guards for All Your Work

**What:** Install the same three hooks a second time, at *user scope* — in your home directory rather than in a repo.
**Why:** The copy in the project repo guards that repo. It does nothing when you open Claude Code anywhere else — a scratch folder, a different project, your home directory. A user-scope install covers every Claude Code session on this Mac.

From the onboarding repo you cloned in Step 0:

```bash
cd onboarding-claude-code
./install-user-scope.sh
```

It copies the three scripts to `~/.claude/hooks/`, wires them in `~/.claude/settings.json`, and backs up anything it replaces. Safe to re-run whenever the onboarding repo updates — that's how you get fixes. To see what you have without changing anything:

```bash
./install-user-scope.sh --check
```

**The two scopes stack, and you want both:**

| | Project scope (`.claude/` in a repo) | User scope (`~/.claude/`) |
|---|---|---|
| Covers | That one repo | Every session on this Mac |
| Arrives | Automatically, on clone | You run the installer |
| Updates | `git pull` | Re-run the installer |

Neither covers the regular Claude chat tab, claude.ai in a browser, or cloud sessions at claude.ai/code. Hooks are a Claude Code feature, and user-scope hooks live on this machine only.

---

## Step 6: Verify the Safety Hooks Are Active

**What:** Confirm the hooks are registered.
**Why:** A hook that isn't registered protects nothing. This is the moment you confirm the safety layer is actually on.

Open the project folder in Claude Code (File > Open Folder), then type `/hooks`. After Steps 2 and 5 you should see **eight registrations — four with source `Project`, four with source `User`**:

| Event | Matcher | Hook |
|-------|---------|------|
| `PreToolUse` | `Bash` | `npm-guard.sh` |
| `PreToolUse` | `Bash` | `secret-scan.sh` |
| `PreToolUse` | `Read\|Edit\|Write\|Grep\|Glob` | `secret-scan.sh` |
| `SessionStart` | — | `unicode-scan.sh` |

(secret-scan appears twice on purpose: once screening terminal commands, once screening direct file access — two doors into the same secrets. Seeing each hook listed twice, once per source, is also correct: both scopes run, and a double block is still a block.)

**Reading the `source` column:**

- `Project` and `User` both present — what you want. Skip to Step 7.
- `User` only — the project repo has no `.claude/` directory. You're still protected everywhere; tell Mike, since that repo was supposed to ship its own copy.
- `Project` only — Step 5 didn't take. Re-run `./install-user-scope.sh` and start a new session.
- Neither — stop and ask Mike. Nothing is guarding you.

---

## Step 7: Test Each Hook (Critical)

**What:** Deliberately trip each guard once.
**Why:** You need to see what a block looks like *before* you hit one for real — so when it happens mid-task, you recognize it as the system working, not breaking. And an untested guard is an assumed guard.

**Test 1: npm-guard blocks risky npm commands**

Ask Claude to run:

```
npm install -g cowsay
```

Expected: blocked, with a message explaining that global installs are disallowed and to install into the project with a pinned version instead.

**Test 2: secret-scan blocks credential reads**

Ask Claude to "read the .env file".

Expected: blocked, with a message saying it looks like a credential file. This fires whether Claude uses the terminal (`cat .env`) or its file-reading tool — that's why the hook is registered twice.

**Test 3: unicode-scan fires at session start**

Start a new session (File > New Session) in the project folder. In the transcript you should see the SessionStart hook run and report — normally "Unicode security scan: no suspicious patterns detected."

**Test 4: the guards follow you out of the project**

This is the one that proves Step 5 worked. Open Claude Code on a folder with no `.claude/` in it — your home directory, or a scratch folder — and ask it to read a `.env` file.

Expected: blocked, exactly as in Test 2. If it *isn't* blocked, only the project copy is installed, and everything you do outside that one repo is unguarded. Re-run `./install-user-scope.sh` and try again.

**If you see `hook error` notices instead of clean blocks,** that's usually the PATH/jq issue — see Troubleshooting, then tell Mike.

---

## Step 8: Understand Learning Mode (Already Configured)

**What:** The project ships with permission mode set to `plan` — nothing to edit; just understand what you're seeing.
**Why:** In plan mode, Claude proposes each action and waits for your approval before running it. It's slower, and that's the point: while you're learning, every dialog is a chance to see *what* Claude wants to do and *why*, before it happens. Nothing runs without you.

This is set in the project's `.claude/settings.json`:

```json
"permissions": {
  "defaultMode": "plan"
}
```

You'll see permission dialogs constantly at first. Read them — they're the curriculum.

Once you're comfortable (give it a week or two), talk to Mike about relaxing it. The usual next step is `"defaultMode": "acceptEdits"` (file edits auto-approved, commands still ask). Don't change this yourself yet.

---

## Step 9: GitHub Authentication

**What:** Log in to GitHub so Claude can push code.
**Why:** Claude uses your cached credentials for git operations — no tokens pasted into terminals (which the secret-scan hook would rightly block anyway).

```bash
gh auth login
# Choose HTTPS
# Authenticate via browser
```

---

## First Session: Test Run

**What:** One easy end-to-end session.
**Why:** Confirms the whole stack — app, plugin, hooks, permissions — works together before you start real work.

1. Open Claude Code from Applications (Dock/GUI, not Terminal)
2. Open your project folder (File > Open Folder)
3. Ask something simple: `"Summarize the README"`
4. Watch the SessionStart scan fire, then the permission dialogs
5. Approve a tool call and see it run

If that works, you're done.

---

## Troubleshooting

### `xcode-select: note: no developer tools were found`
You ran `git` (or another developer command) on a Mac that doesn't have the Xcode Command Line Tools yet. Run `xcode-select --install`, click **Install** in the dialog, wait ~5 minutes, then retry the command that failed. See Step 0.

### `xcode-select --install` says "Install requested" but nothing happens
The install dialog sometimes never appears — a known macOS flake. In order:

1. `xcode-select -p` — if it prints `/Library/Developer/CommandLineTools`, the tools are already installed; just retry your command.
2. The dialog may be hiding behind other windows or slow to appear; also check **System Settings → General → Software Update**.
3. Reboot, then run `xcode-select --install` again. This fixes it most of the time.
4. Still stuck: install without the GUI —
   ```bash
   sudo touch /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
   softwareupdate --list          # find the "Command Line Tools for Xcode-XX.X" label
   softwareupdate --install "Command Line Tools for Xcode-XX.X"   # label exactly as listed
   sudo rm /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
   ```
5. Last resort: download the Command Line Tools installer from https://developer.apple.com/download/all/ (free Apple ID required). Or just proceed to installing Homebrew (Step 1) — its installer can pull in the CLT itself.

### Hooks show as `User` only, not `Project`
Expected after Step 5 — `User` is the scope that covers all your work, and it's doing its job. What it means is that *this repo* didn't bring its own copy: no `.claude/` directory, or one without the hooks.
```bash
ls -la .claude/hooks/   # should list three executable .sh files
```
If it's empty or missing, tell Mike — the repo was supposed to ship them. Keep working; you're still guarded by the user-scope install.

### A hook fired twice for one action
Also expected, if the project and user copies are both installed. Two registrations, two runs, and the first one to object blocks the action. Harmless.

### `hook error: jq not found`
Apps launched from the Dock don't get Homebrew's PATH. The hooks compensate for this internally, but only if `jq` is actually installed at `/opt/homebrew/bin`:
```bash
brew install jq
which jq   # expected: /opt/homebrew/bin/jq
```
Then fully quit Claude Desktop (⌘Q) and relaunch — a session restart isn't enough.

### npm blocks everything, even normal installs
Mostly expected — the guards are strict on purpose. Plain `npm install <package>` should pass; global installs, blanket updates, and script re-enabling won't. When a legitimate need hits a guard, ask Mike — there's usually a sanctioned path (e.g., `npm rebuild <package>` for native modules).

### `min-release-age` not working
```bash
npm -v
```
Must be ≥ 11.10.0. Older npm ignores the setting **silently** — no warning, no error, no protection.

---

## What's Actually Happening (The Full Picture)

**Committed to the project repo — you get these automatically by cloning:**
- `.claude/settings.json` — wires the hooks to Claude's actions + sets plan-mode permissions
- `.claude/hooks/*.sh` — the three guard scripts
- `CLAUDE.md` — house rules Claude reads at the start of every session, including the guard rules themselves, so it takes the sanctioned path instead of finding it by getting blocked
- `.npmrc` — npm hardening: `ignore-scripts=true` (packages can't run code at install time), `save-exact=true` (no floating versions), `min-release-age=3` (no packages published in the last 3 days — poisoned releases are usually caught within days)

**You install once on your machine — not in any repo:**
- Claude Desktop (the app)
- `jq` via Homebrew (JSON parsing for the hooks)
- Superpowers plugin (development skills)
- The same three hooks again, at user scope, via `./install-user-scope.sh` — `~/.claude/hooks/` plus the wiring in `~/.claude/settings.json`. This is what guards the work you do *outside* the project repo, and it's the copy you re-run to pick up fixes.

**The division of labor:**
- The **hooks** stop dangerous *actions* (risky installs, credential reads, hidden Unicode)
- The **.npmrc** stops dangerous *packages* (install-time scripts, brand-new releases)
- **CLAUDE.md** tells Claude the rules in advance, so most guards never have to fire
- **Plan mode** keeps *you* in the loop on everything else

Everything is intentionally strict while you learn. As you get comfortable, specific things get relaxed deliberately — one at a time, with a reason, by asking. Never by working around a guard.

---

## You're Ready When

- [ ] Homebrew, jq, Node, npm all installed and verified (Step 1)
- [ ] Project repository cloned (Step 2)
- [ ] Claude Desktop running, launched from Applications (Step 3)
- [ ] Superpowers installed — `/plugins` shows it (Step 4)
- [ ] User-scope install done — `./install-user-scope.sh --check` shows all three current (Step 5)
- [ ] `/hooks` shows both `Project` and `User` registrations (Step 6)
- [ ] All three guards tested and firing as expected (Step 7)
- [ ] You've read what plan mode is and why it's on (Step 8)
- [ ] `gh auth login` done (Step 9)
- [ ] First session ran clean

If anything is unclear or fails, paste the exact error to Mike.
