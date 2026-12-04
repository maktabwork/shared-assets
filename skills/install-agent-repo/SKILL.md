---
name: Install Agent Repo
description: Install a maktabwork repository onto the VPS agent worker — clone it once, detect its checks, prove they pass at HEAD, write its policy, and stop before anything merges. Use when asked to install, add, enable, or onboard a repo for the agent, or when a ticket names a repo that is not installed yet.
---

# Install Agent Repo

One run installs one repository. It ends with a short report and at most four asks for the human. It never merges anything and never enables a timer.

## Hard rules

- Only repositories under `maktabwork/`. Anything else: stop and report.
- Never write to `/srv/projects/**` (staging, production). Those are deploy targets.
- Never use an org-wide token. Each repo gets its own token in `/home/agent/.config/maktab-agent.env` as `GH_TOKEN_<REPO_UPPER>`. Missing token = ask, do not substitute another.
- Never run `composer install` or `npm install` inside a worktree. The base clone is the only place dependencies change.
- Never print a token or key, and never write one to a file inside a repo.
- Stop immediately if the repository's checks fail on a clean default branch. A repo that is already red never gets an agent.
- Do not modify the worker script while installing. If the worker cannot read `repos/*.json`, stop and report the exact change needed.

## Inputs

- `repo` — the name after `maktabwork/`, for example `router`.
- Optional: `label` (defaults to `repo:<repo>`), `gate` (defaults to `manual`), `default_branch` (defaults to the repo's default).

Derive everything else. Do not ask for what you can inspect.

## Procedure

1. **Preflight.** Confirm `maktabwork/<repo>` exists and is private. Read its default branch. Confirm the base path `/srv/agent/<repo>` is free or is already a clean checkout of the same repo.
2. **Clone once.** `git clone https://github.com/maktabwork/<repo>.git /srv/agent/<repo>` as `agent`. Never clone into `/srv/projects`. Set the git identity to `Maktab Agent <agent@maktab.work>` if not already set.
3. **Detect checks.** Run `scripts/detect-checks.sh /srv/agent/<repo>`. It prints JSON: `{"stack": "...", "checks": ["..."], "installed": true|false}`. No checks detected = stop (exit 3) and report the file types you saw.
4. **Install dependencies once**, only if the detector says they are missing. Record the exact commands and their duration.
5. **Prove HEAD is green.** On a clean checkout of the default branch, run every check in order. Record command, exit code, and duration. If any fails: stop, report the failing command and its output tail. Do not continue installing.
6. **Write the repo policy** to `/srv/agent/vps-agent/repos/<repo>.json`:

   ```json
   {
     "repo": "maktabwork/router",
     "base": "/srv/agent/router",
     "default_branch": "main",
     "label": "repo:router",
     "gate": "manual",
     "checks": ["..."],
     "check_timeout_seconds": 1800,
     "token_env": "GH_TOKEN_ROUTER",
     "onboarded_at": "2026-12-04T00:00:00Z",
     "paused": true
   }
   ```

   `gate` is one of `auto` (merge on green), `staging` (merge after staging is verified), `tag` (merge only with a release tag), `manual` (open the PR and stop). Default is `manual`.
7. **Write a short `AGENTS.md`** at the base clone root if one does not exist: key folders, where tests live, how to run a single test, conventions worth knowing. Under 100 lines. Never copy `HANDOFF.md` into it.
8. **Create the pause flag** `/srv/agent/state/<repo>.paused` so the worker skips this repo until the human clears it.
9. **Check the repo's pipeline.** List the last workflow run on the default branch. Record the workflow name, conclusion, and URL. Missing pipeline on a repo whose gate is not `manual` = stop and ask.
10. **Dry run.** Run the worker for this repo with no tickets: `WORKER_REPO=<repo> /srv/agent/bin/worker`. It must exit 0 and log "no work". Anything else: report and stop.
11. **Report** in the exact format below. Then stop. Do not merge, do not unpause, do not enable a timer.

## Report format

```
REPO      maktabwork/<repo>
BASE      /srv/agent/<repo>
STACK     <stack>
CHECKS    <n> commands, all green at <sha> (<total duration>)
PIPELINE  <workflow name> — <conclusion> — <url>
POLICY    repos/<repo>.json (gate: <gate>, paused: true)
DRY RUN   exit 0, "no work"
NEEDS YOU
  1. ...
```

`NEEDS YOU` is empty when nothing is missing. At most four items, each a single action the human can take.

## What only the human can provide

Ask for these, and only these, when missing:

1. **A GitHub token scoped to this repo.** Create a fine-grained PAT for `maktabwork/<repo>` (`Contents` read/write, `Pull requests` read/write, `Actions` read, `Checks` read, `Metadata` read) and put it in `/home/agent/.config/maktab-agent.env` as `GH_TOKEN_<REPO_UPPER>`. Never accept one in chat.
2. **The merge gate.** One of `auto`, `staging`, `tag`, `manual`. Default `manual`.
3. **Test secrets** the suite needs (database URL, API keys), or an explicit "none".
4. **The ticket label** that routes to this repo, if it is not `repo:<repo>`.

## Refuse and report when

- The repo is not under `maktabwork/`, or is public.
- No checks are detected.
- Any check fails at HEAD.
- The token is missing or is broader than this repo.
- The worker cannot read `repos/*.json`.
- The repo's deploy pipeline is missing while the gate is not `manual`.

A refusal is a success. It means the agent will not touch a repo it cannot verify.
