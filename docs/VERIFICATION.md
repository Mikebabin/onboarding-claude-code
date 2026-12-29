# Verification: let the agent check its own work

The safety hooks stop an agent doing damage. This is the other half: making it prove that
what it built works, so that you are not the one who finds out.

Without this you are the verifier. The agent writes code, you open the app, you paste back a
screenshot or an error, and it tries again. You cannot hand it a second task while you are
busy checking the first.

## The four pieces

| Piece | What it is | Why |
|---|---|---|
| A verification skill | `.claude/skills/verify/SKILL.md` in the project: how to start the app, drive it and read the result | A new session knows how to check its work without being told, and stops writing a throwaway script each time |
| A feature map | A table inside that skill: each feature, where it is, and the ids or endpoints that reach it | "The sidebar is broken" becomes something the agent can find and open |
| Saved check scripts | `scripts/drive.mjs` and whatever else the skill calls, committed in the project | Checks get better over time instead of being rewritten and thrown away |
| Hard checks | Tests, lint rules and CI steps that go red | Rules written as prose get forgotten. A failing check does not |

## Set it up in a project

1. Copy the pieces in:

   ```bash
   mkdir -p <project>/.claude/skills/verify <project>/scripts
   cp skills/verify/SKILL.md.template <project>/.claude/skills/verify/SKILL.md
   cp scripts/drive.mjs scripts/check_version.sh <project>/scripts/
   ```

2. Ask Claude Code, in the project, to fill in the skill:

   > Fill in `.claude/skills/verify/SKILL.md` for this project. Read the code to build the
   > feature map; every id and endpoint you list must exist. Then run each command in the
   > skill for real, and make each check fail once on purpose to prove it can.

3. Read the feature map yourself. It is the part you know better than the agent does.
4. Commit it. From then on the "Testing and review policy" in `CLAUDE.md` tells Claude to
   follow the skill before it says a change works.

`scripts/drive.mjs` needs Node 22 or newer and Chrome, nothing else. `check_version.sh` is an
example of a hard check; set `VERSION_FILE`, `VERSION_PATTERN` and `WATCH` at the top for your
project, or delete it if you have no such rule.

## Hard before soft

Rules in `CLAUDE.md` and skills are soft: the agent usually follows them and sometimes
forgets. A test, a lint rule or a CI step is hard: the build goes red.

Every time you correct the agent in review, ask whether a machine could have caught it. If
you have made the same correction twice, the answer is to write the check, not another
sentence. Keep `CLAUDE.md` for what cannot be checked.

## Rules for the checks themselves

- **A check that cannot fail is worthless.** When you add one, break the thing it guards once
  and watch it go red.
- **Read-only on anything live.** A check against a deployed site only reads. `drive.mjs`
  refuses a `--steps` file for a URL that is not localhost unless you pass `--allow-live`.
- **No secrets in checks.** For a site behind a sign-in, put the sign-in in your own netrc
  file and have the check call `curl -n`, which reads it by itself. The agent never sees it,
  and `secret-scan` blocks it from opening the file.
- **Say what a check costs.** Each script's header says how many network requests it makes
  and to whom, so nobody runs a rate-limited one in a loop by accident.
- **Say what was not checked.** Some things only a person can judge: how it feels on a real
  phone, hardware, taste. The skill lists them so the agent asks for exactly those.

## When to add more

Start with one agent and one project. Run several agents at once only when you would merge
what one of them produced without reading every line, because the checks would have caught a
mistake. Adding agents before that point multiplies the reviewing you have to do.

A cheap second step is a fresh reviewer: before merging a change that touches several files,
have one new agent read the diff without being told what the first one concluded. The
template's policy section asks for this.

## Testing these scripts

```bash
./tests/verify-tests.sh
```

It proves both scripts in both directions: the browser walk passes a good page and fails a
page that throws, and the version check passes a versioned change and fails an unversioned
one. The browser cases are skipped, and say so, on a machine without Chrome.
