# coding-agent-o11y

A local session viewer for coding agents, built on Grafana's
[agento11y](https://github.com/grafana/agento11y) in local-only mode. It
records every session on your machine and serves a viewer at
`http://127.0.0.1:8765`: sessions, turns, tool calls with their arguments, token
use and estimated cost, search over prompts and tool output, and analytics.
**Nothing leaves your machine.** No Grafana Cloud credentials are written, and
the CLI's anonymous usage statistics are switched off.

```sh
git clone https://github.com/wojukasz/coding-agent-o11y ~/coding-agent-o11y
cd ~/coding-agent-o11y && ./install.sh
agent-viewer run pi        # or omp, claude, opencode, codex, cursor
agent-viewer open          # the viewer
agent-viewer sync          # import sessions you already have
```

## What it looks like

![Sessions grouped by model](docs/img/sessions.png)

![A session: every tool call, its arguments and result](docs/img/session-omp-terra.png)

Sessions, tool calls, tokens and estimated cost, from Pi, OpenCode and
oh-my-pi on local and OpenAI models. More screenshots and how they were made:
[docs/demo.md](docs/demo.md).

## Agents

| Agent | Status |
|---|---|
| [Pi](https://pi.dev) | **Tested.** Install and a live capture on a local model checked. The history import ran but found 0 sessions on the test machine, so it is untested on real data. |
| [oh-my-pi](https://github.com/can1357/oh-my-pi) (`omp`) | **Tested.** Capture and history import checked. History needs the converter in this repo (below). |
| Claude Code | Added. Install and history import checked (the plugin shows as enabled; 13 sessions planned in a dry run). A live capture was **not** tested. |
| OpenCode | Added. Install and a live capture on a local model checked; history import checked in a dry run. |
| Codex | Added, **untested**: `codex` is not on the `PATH` of the machine this was written on. History import ran in a dry run and found no sessions in range. Live capture is set up by `agent-viewer run codex`, which uses agento11y's launcher. |
| Cursor | Added, **untested**: Cursor is not installed on the machine this was written on. The hook install was run once in a scratch home and wrote `~/.cursor/hooks.json`; no capture or import was seen. |
| Copilot, Kiro, Vibe, ChatGPT desktop | Supported by agento11y, **not wired here**. |

"Checked" means run once on Linux, not a test suite.

## What this adds to agento11y

agento11y already has launchers and importers for these agents. This repo is a
thin, opinionated wrapper around it, plus the parts it does not cover:

- **One command, local only.** No prompts, no Cloud. The CLI is downloaded at a
  pinned version and checked against the release's SHA-256 file, and the Pi and
  omp extension is pinned too.
- **oh-my-pi support.** agento11y's extension loads in omp through omp's Pi
  compatibility layer (`omp -e`), and a converter imports omp's existing
  sessions, which `agento11y history import pi` rejects (omp writes a `title`
  record where the importer expects the session header).
- **One front end for several agents:** `agent-viewer run|sync|open|status`.
- **Optional forwarding to your own OpenTelemetry collector**, so the same
  metrics reach your own Grafana stack.

## Install

Needs `curl`, `tar`, and at least one supported agent on your `PATH`. omp also
needs `npm` or `bun` and `python3` (for the session converter). Linux and macOS.

```sh
./install.sh --dry-run                  # what would change
./install.sh                            # Pi and omp, whichever are on PATH
./install.sh --host claude,opencode,codex,cursor   # the others, on request
./install.sh --host all                 # every supported agent on PATH
```

`install.sh` is safe to re-run. It never overwrites an existing
`~/.config/agento11y/config.env`. In order, it:

1. puts the pinned agento11y release in `~/.local/bin` after checking its SHA-256;
2. sets up each chosen agent (table below);
3. writes a local-only `~/.config/agento11y/config.env`, with automatic plugin
   updates off;
4. links `agent-viewer` and `agent-viewer-convert-omp` into `~/.local/bin`.

| Agent | What the install changes |
|---|---|
| Pi | `pi install npm:@grafana/agento11y-pi@<pinned>`: one entry in Pi's `settings.json` and a package directory under `~/.pi/agent/npm` |
| omp | The pinned extension in `~/.local/share/coding-agent-o11y/ext`, loaded with `omp -e`. omp's own config is not touched. |
| Claude Code | `agento11y claude install`: adds the `grafana/agento11y` marketplace and enables its plugin in `~/.claude/settings.json`. **Not pinned**: it tracks the default branch of that repository. |
| OpenCode | `agento11y opencode install`: adds `@grafana/agento11y-opencode` to OpenCode's `opencode.json`. **Not pinned.** |
| Codex | Nothing at install time. `agent-viewer run codex` starts agento11y's launcher, which sets up Codex's capture hooks; you trust them once with `/hooks` inside Codex. |
| Cursor | `agento11y agents reconcile --agents cursor`: writes hooks to `~/.cursor/hooks.json`. **Not pinned.** |

Claude Code, OpenCode and Cursor change that agent's own configuration, so
`./install.sh` leaves them out unless you name them with `--host`. It tells you when it finds
them.

npm may warn that `protobufjs` has an unapproved install script; the extension
works without it.

## Use

```sh
agent-viewer run pi [pi args]            # start the receiver if needed, then run the agent
agent-viewer run omp [omp args]          # loads the extension with -e
agent-viewer run claude [claude args]
agent-viewer run opencode [opencode args]
agent-viewer run codex [codex args]
agent-viewer run cursor                  # Cursor is a GUI: starts the receiver only
agent-viewer open                        # open the viewer
agent-viewer status
agent-viewer sync                        # import sessions from the last 30 days
agent-viewer sync --host omp --since 90d
agent-viewer sync --dry-run
```

Capture attaches to a running receiver and never starts one; `run` does that for
you. If you launch an agent yourself, run `agent-viewer ensure` first. For omp
you can also make capture permanent by adding the path printed by
`agent-viewer extension` to the `extensions:` list in `~/.omp/agent/config.yml`.
Without a receiver, the agents carry on without capture.

### What `sync` imports

- **Pi, Claude Code, OpenCode, Codex, Cursor:** `agento11y history import <agent>`, from each
  agent's own session store.
- **omp:** Pi-shaped copies of the top-level session files in
  `~/.omp/agent/sessions` and `~/.omp/profiles/*/agent/sessions` (title line
  dropped, a `session_info` line added, modification times kept), imported the
  same way. The originals are never modified. A session copied between omp
  profiles is converted once. Sub-agent and advisor files are skipped.
- With `--host auto` (the default), only agents on your `PATH` are imported.
- Sessions modified in the last few minutes are skipped as still running.
  Re-running skips turns already imported.

### Forwarding to your own collector

`./install.sh --forward-otlp <url>` also forwards the viewer's OTLP metrics and
traces to a collector of yours. agento11y refuses plain-HTTP loopback
destinations, so use the address of a container or another host (for example
`http://172.31.250.10:4318` for a collector in a docker network). Forwarded
signals are metadata only: tokens, model and tool names, timing. Prompts,
responses and tool input and output stay local. They use standard GenAI metric
names (`gen_ai_client_token_usage`, `gen_ai_client_operation_duration_seconds`,
and others), so filter by job if your agent also exports the same names. Pi and
omp sessions carry job `sigil-pi` and agent name `pi`.

## What leaves the machine

| Item | Where it goes |
|---|---|
| Sessions: prompts, responses, tool input and output, reasoning | The local store, `~/.local/state/agento11y`, on your disk only |
| Metadata (tokens, model, tool names, timing) | Nowhere, unless you pass `--forward-otlp`; then only to that URL |
| agento11y CLI usage statistics | Off (`AGENTO11Y_ANONYMOUS_USAGE_STATS=disabled`) |
| Grafana Cloud | Nothing: no endpoint or token is configured |

The viewer's "Cloud forwarding: Metadata only" badge describes the capture mode
of the forwarding switch, not a connection. `agento11y doctor` lists the real
recipients and delivery counters.

## Limits

- **Version drift.** agento11y tests its Pi extension against Pi 1.4.0. This repo
  was tried with Pi 1.10.0, oh-my-pi 19.7.0 and OpenCode 2.5.1 on Linux. Pinned versions protect you from agento11y changes, not from a newer
  agent breaking an integration.
- **oh-my-pi is labelled `pi`.** The extension reports the agent name `pi`, so omp and Pi sessions share one agent label in the viewer.
- **omp is not a supported host** upstream; it works through omp's Pi
  compatibility layer.
- **Claude Code, OpenCode and Cursor integrations are not pinned** (see the install
  table); `AGENTO11Y_AUTO_UPDATE=false` only stops later refreshes.
- **Skills on omp.** The extension only recognises a skill read from a catalogue
  that Pi supplies, and oh-my-pi supplies none and reads skills as
  `skill://<name>`. `install.sh` therefore patches the omp copy of the extension
  (`patches/omp-skill-urls.py`, one added branch; Pi's copy is untouched) so a
  `skill://` read counts as a use of that skill. Checked once with a live omp
  session: the Skills tab showed the skill. Imported history (`sync`) never shows
  skills for any agent, because agento11y's importers do not look for them. If
  the patch cannot be applied (a different extension version), `install.sh` says so.
- **A second copy of every session** is stored by the viewer.
- **Not tested** on macOS or Windows, no Claude Code live capture, and nothing for Codex or Cursor.
- Converted omp sessions are a snapshot of the last `sync`; run it again for
  newer sessions.

## Uninstall

```sh
./uninstall.sh
```

It stops the receiver, unregisters the Pi package, the Claude Code plugin and
the Cursor hooks, and removes the links and the omp extension. It does not edit OpenCode's config:
remove `@grafana/agento11y-opencode` from the plugins list in `opencode.json`.
The agento11y binary, `~/.config/agento11y` and the store (your imported
sessions) are left; delete them yourself to remove everything.

## Upstream

The importer's inability to read omp sessions is a small change in agento11y
(accept a leading record before the session header). Once that is in, the
converter can go.

## Licence

MIT for the scripts in this repo. agento11y is Apache-2.0 and is downloaded,
not included. Pi, oh-my-pi, Claude Code and OpenCode are separate projects.
