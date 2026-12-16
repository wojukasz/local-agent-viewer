#!/bin/sh
# Install a local session viewer for coding agents, using Grafana's agento11y in
# local-only mode. Tested with Pi (pi.dev) and oh-my-pi (omp); Claude Code,
# OpenCode, Codex and Cursor are also wired, less thoroughly (see the README).
#
# Installs, all under your home directory and nothing system-wide:
#   - the agento11y CLI at the pinned release, checksum-verified, into ~/.local/bin
#   - the integration for each agent you choose:
#       pi:       the pinned extension, registered with `pi install npm:@grafana/agento11y-pi@<version>`
#       omp:      the pinned extension, in ~/.local/share/coding-agent-o11y/ext, loaded with `omp -e`
#       claude:   `agento11y claude install`: adds a Claude Code plugin and marketplace entry
#       opencode: `agento11y opencode install`: adds a plugin to OpenCode's config
#   - ~/.config/agento11y/config.env in local-only mode, when it does not exist yet
#   - agent-viewer and agent-viewer-convert-omp, linked into ~/.local/bin
# Nothing is sent to Grafana Cloud: no credentials are written, and the CLI's
# anonymous usage statistics are switched off.
#
#       codex:    nothing at install time; `agent-viewer run codex` lets agento11y set up Codex's hooks
#       cursor:   `agento11y agents reconcile --agents cursor`: writes ~/.cursor/hooks.json
# Usage: ./install.sh [--host auto|all|pi,omp,claude,opencode,codex,cursor] [--dry-run] [--forward-otlp <url>]
#   --host <h>            which agents to set up. auto (default): Pi and omp, when on PATH.
#                         all: every supported agent on PATH. Or a comma-separated list.
#                         Claude Code, OpenCode and Cursor change that agent's own config, so
#                         they are never part of auto.
#   --forward-otlp <url>  also forward the app's OTLP metrics and traces to <url>, a
#                         collector of yours. agento11y refuses plain-HTTP loopback
#                         URLs; use the address of a container or another host.
set -eu

REPO=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=/dev/null
. "$REPO/versions.env"

BIN_DIR=${PREFIX:-$HOME/.local}/bin
DATA=${XDG_DATA_HOME:-$HOME/.local/share}/coding-agent-o11y
CONF=${XDG_CONFIG_HOME:-$HOME/.config}/agento11y
DRY=0
FORWARD=
HOST=auto
WARNINGS=0

while [ $# -gt 0 ]; do
  case $1 in
    -n | --dry-run) DRY=1 ;;
    --host)
      [ $# -ge 2 ] || { echo "install.sh: --host needs auto, all or a list of pi, omp, claude, opencode, codex, cursor" >&2; exit 2; }
      HOST=$2
      shift
      ;;
    --forward-otlp)
      [ $# -ge 2 ] || { echo "install.sh: --forward-otlp needs a URL" >&2; exit 2; }
      FORWARD=$2
      shift
      ;;
    *) echo "usage: $0 [--host auto|all|pi,omp,claude,opencode,codex,cursor] [--dry-run] [--forward-otlp <url>]" >&2; exit 2 ;;
  esac
  shift
done

ok() { printf 'ok       %s\n' "$*"; }
skip() { printf 'skipped  %s\n' "$*"; }
plan() { printf 'would    %s\n' "$*"; }
warn() { printf 'warn     %s\n' "$*" >&2; WARNINGS=$((WARNINGS + 1)); }
die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

sha256_of() {
  if have sha256sum; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# ---- which agents ------------------------------------------------------------
WANT_PI=0
WANT_OMP=0
WANT_CLAUDE=0
WANT_OPENCODE=0
WANT_CODEX=0
WANT_CURSOR=0
case $HOST in
  auto)
    have pi && WANT_PI=1
    have omp && WANT_OMP=1
    [ $((WANT_PI + WANT_OMP)) -gt 0 ] || die "neither pi nor omp is on PATH; install one first (https://pi.dev or https://github.com/can1357/oh-my-pi), or pass --host claude, opencode, codex or cursor"
    have claude && NOTE_CLAUDE=1
    have opencode && NOTE_OPENCODE=1
    ;;
  all)
    have pi && WANT_PI=1
    have omp && WANT_OMP=1
    have claude && WANT_CLAUDE=1
    have opencode && WANT_OPENCODE=1
    have codex && WANT_CODEX=1
    { have cursor || [ -d "$HOME/.cursor" ]; } && WANT_CURSOR=1
    [ $((WANT_PI + WANT_OMP + WANT_CLAUDE + WANT_OPENCODE + WANT_CODEX + WANT_CURSOR)) -gt 0 ] || die "no supported agent is on PATH"
    ;;
  *)
    old_ifs=$IFS
    IFS=,
    for h in $HOST; do
      case $h in
        pi) WANT_PI=1 ;;
        omp) WANT_OMP=1 ;;
        claude) WANT_CLAUDE=1 ;;
        opencode) WANT_OPENCODE=1 ;;
        codex) WANT_CODEX=1 ;;
        cursor) WANT_CURSOR=1 ;;
        *) die "unknown host '$h': use pi, omp, claude, opencode, codex or cursor" ;;
      esac
    done
    IFS=$old_ifs
    ;;
esac
NOTE_CLAUDE=${NOTE_CLAUDE:-0}
NOTE_OPENCODE=${NOTE_OPENCODE:-0}

# ---- 1. the agento11y CLI ----------------------------------------------------
install_cli() {
  want="v$AGENTO11Y_VERSION"
  if have agento11y && [ "$(agento11y --version 2>/dev/null | head -1)" = "$want" ]; then
    skip "agento11y $want ($(command -v agento11y))"
    return 0
  fi
  case $(uname -s) in Linux) os=linux ;; Darwin) os=darwin ;; *) die "unsupported OS $(uname -s)" ;; esac
  case $(uname -m) in x86_64 | amd64) arch=amd64 ;; arm64 | aarch64) arch=arm64 ;; *) die "unsupported CPU $(uname -m)" ;; esac
  tag="plugins/agento11y/v$AGENTO11Y_VERSION"
  base="https://github.com/grafana/agento11y/releases/download/$tag"
  asset="agento11y_${AGENTO11Y_VERSION}_${os}_${arch}.tar.gz"
  if [ "$DRY" = 1 ]; then plan "download $asset from $tag, verify its checksum, install to $BIN_DIR/agento11y"; return 0; fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -o "$tmp/$asset" "$base/$asset" || die "could not download $base/$asset"
  curl -fsSL -o "$tmp/sums" "$base/agento11y_${AGENTO11Y_VERSION}_checksums.txt" || die "could not download the checksum file"
  expected=$(grep " $asset\$" "$tmp/sums" | cut -d' ' -f1)
  [ -n "$expected" ] || die "no checksum listed for $asset"
  [ "$(sha256_of "$tmp/$asset")" = "$expected" ] || die "checksum mismatch for $asset"
  tar -xzf "$tmp/$asset" -C "$tmp" agento11y || die "$asset has no agento11y binary"
  mkdir -p "$BIN_DIR"
  mv "$tmp/agento11y" "$BIN_DIR/agento11y"
  chmod +x "$BIN_DIR/agento11y"
  ok "agento11y $want -> $BIN_DIR/agento11y (sha256 verified)"
}

# ---- 2a. the extension for Pi ------------------------------------------------
install_pi() {
  spec="npm:@grafana/agento11y-pi@$AGENTO11Y_PI_VERSION"
  if pi list 2>/dev/null | grep -q "$spec\$"; then
    skip "pi package $spec"
    return 0
  fi
  if [ "$DRY" = 1 ]; then plan "pi install $spec"; return 0; fi
  # An unpinned entry from `agento11y pi install` is replaced by the pinned one.
  pi remove npm:@grafana/agento11y-pi >/dev/null 2>&1 || true
  pi install "$spec" >/dev/null 2>&1 || die "pi could not install $spec"
  ok "pi package $spec"
}

# ---- 2b. the extension for omp -----------------------------------------------
install_omp() {
  dir=$DATA/ext/node_modules/@grafana/agento11y-pi
  if [ -f "$dir/package.json" ] && grep -q "\"version\": \"$AGENTO11Y_PI_VERSION\"" "$dir/package.json"; then
    skip "@grafana/agento11y-pi $AGENTO11Y_PI_VERSION for omp"
    patch_omp_skills "$dir"
    return 0
  fi
  if [ "$DRY" = 1 ]; then plan "install @grafana/agento11y-pi@$AGENTO11Y_PI_VERSION into $DATA/ext, then patch it to count skill:// reads"; return 0; fi
  mkdir -p "$DATA/ext"
  if have npm; then
    # --legacy-peer-deps: omp supplies the @mariozechner/pi-* peers itself.
    (cd "$DATA/ext" && npm install --legacy-peer-deps --no-audit --no-fund --no-save "@grafana/agento11y-pi@$AGENTO11Y_PI_VERSION" >/dev/null 2>&1) \
      || die "npm could not install @grafana/agento11y-pi@$AGENTO11Y_PI_VERSION"
  elif have bun; then
    (cd "$DATA/ext" && { [ -f package.json ] || echo '{"private":true}' >package.json; } && bun add "@grafana/agento11y-pi@$AGENTO11Y_PI_VERSION" >/dev/null 2>&1) \
      || die "bun could not install @grafana/agento11y-pi@$AGENTO11Y_PI_VERSION"
  else
    die "npm or bun is needed to install the extension for omp"
  fi
  ok "@grafana/agento11y-pi $AGENTO11Y_PI_VERSION -> $DATA/ext (load it with omp -e)"
  patch_omp_skills "$dir"
}

# oh-my-pi reads skills as skill://<name>, which the extension does not match to a
# skill, so the viewer's Skills tab stays empty. patches/omp-skill-urls.py adds that
# match to the omp copy of the extension only.
patch_omp_skills() {
  if [ "$DRY" = 1 ]; then plan "patch the omp copy of the extension to count skill:// reads"; return 0; fi
  have python3 || { warn "python3 not found: skill:// reads on omp will not show in the Skills tab"; return 0; }
  if python3 "$REPO/patches/omp-skill-urls.py" "$1/dist/index.js" >/dev/null 2>&1; then
    ok "omp extension counts skill:// reads"
  else
    warn "could not patch the omp extension for skill:// reads (is it the pinned version?); the Skills tab stays empty for omp"
  fi
}

# ---- 2c. Claude Code and OpenCode ---------------------------------------------
# agento11y does these installs itself. They change the agent's own config
# (Claude Code: ~/.claude/settings.json and a marketplace clone; OpenCode:
# opencode.json), and neither is pinned to a version: the Claude Code plugin comes
# from the default branch of github.com/grafana/agento11y, and OpenCode gets
# @grafana/agento11y-opencode. AGENTO11Y_AUTO_UPDATE=false stops later refreshes.
install_hook_host() {
  agent=$1
  if [ "$DRY" = 1 ]; then plan "agento11y $agent install  (changes $agent's own config)"; return 0; fi
  out=$(DO_NOT_TRACK=1 agento11y "$agent" install --json 2>/dev/null | tail -1) || true
  case $out in
    *'"status":"installed"'*) ok "$agent integration installed" ;;
    *'"status":"already_installed"'*) skip "$agent integration already installed" ;;
    *'"status":"missing_host"'*) warn "$agent is not installed for this user; install it and re-run" ;;
    *) warn "agento11y could not install the $agent integration: ${out:-no output}" ;;
  esac
}

# Cursor: hooks in ~/.cursor/hooks.json, installed non-interactively.
install_cursor() {
  if [ "$DRY" = 1 ]; then plan "agento11y agents reconcile --agents cursor  (writes ~/.cursor/hooks.json)"; return 0; fi
  out=$(DO_NOT_TRACK=1 agento11y agents reconcile --agents cursor --json </dev/null 2>/dev/null | tail -1) || true
  case $out in
    *'"status":"installed"'*) ok "cursor hooks installed" ;;
    *'"status":"already_installed"'*) skip "cursor hooks already installed" ;;
    *) warn "agento11y could not install the cursor hooks: ${out:-no output}" ;;
  esac
}

# ---- 3. local-only configuration ---------------------------------------------
install_config() {
  if [ -f "$CONF/config.env" ]; then
    skip "$CONF/config.env exists; not changed"
    if ! grep -q '^AGENTO11Y_LOCAL=true' "$CONF/config.env"; then
      warn "$CONF/config.env does not set AGENTO11Y_LOCAL=true: the extension would use its Cloud settings. Add the line, or move the file aside and re-run."
    fi
  elif [ "$DRY" = 1 ]; then
    plan "write $CONF/config.env (local only, usage statistics off)"
  else
    mkdir -p "$CONF"
    chmod 700 "$CONF"
    {
      echo "# Written by coding-agent-o11y/install.sh. Local only: no Cloud credentials."
      echo "AGENTO11Y_LOCAL=true"
      if [ -n "$FORWARD" ]; then echo "AGENTO11Y_LOCAL_FORWARD=true"; else echo "AGENTO11Y_LOCAL_FORWARD=false"; fi
      echo "AGENTO11Y_ANONYMOUS_USAGE_STATS=disabled"
      echo "AGENTO11Y_AUTO_UPDATE=false"
    } >"$CONF/config.env"
    chmod 600 "$CONF/config.env"
    ok "$CONF/config.env (local only)"
  fi

  [ -n "$FORWARD" ] || return 0
  if [ -f "$CONF/forwarding.toml" ]; then
    skip "$CONF/forwarding.toml exists; not changed"
  elif [ "$DRY" = 1 ]; then
    plan "write $CONF/forwarding.toml forwarding OTLP to $FORWARD"
  else
    printf '[[destinations]]\nname = "local-stack"\notlp_endpoint = "%s"\n' "$FORWARD" >"$CONF/forwarding.toml"
    chmod 600 "$CONF/forwarding.toml"
    ok "$CONF/forwarding.toml -> $FORWARD"
  fi
  [ "$DRY" = 1 ] && return 0
  grep -q '^AGENTO11Y_LOCAL_FORWARD=true' "$CONF/config.env" 2>/dev/null \
    || warn "forwarding needs AGENTO11Y_LOCAL_FORWARD=true in $CONF/config.env"
}

# ---- 4. commands -------------------------------------------------------------
link() {
  src=$1 dest=$2
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then skip "$dest"; return 0; fi
  if [ -e "$dest" ] || [ -L "$dest" ]; then warn "$dest exists and is not this repo's; move it aside and re-run"; return 0; fi
  if [ "$DRY" = 1 ]; then plan "link $dest -> $src"; return 0; fi
  mkdir -p "$(dirname "$dest")"
  ln -s "$src" "$dest"
  ok "$dest -> $src"
}

have curl || die "curl not found"
have tar || die "tar not found"
[ "$WANT_OMP" = 1 ] && ! have python3 && warn "python3 not found: agent-viewer sync needs it for omp sessions"
[ "$DRY" = 1 ] && echo "Dry run: nothing below is changed."

install_cli
[ "$WANT_PI" = 1 ] && install_pi
[ "$WANT_OMP" = 1 ] && install_omp
[ "$WANT_CLAUDE" = 1 ] && install_hook_host claude
[ "$WANT_OPENCODE" = 1 ] && install_hook_host opencode
[ "$WANT_CURSOR" = 1 ] && install_cursor
install_config
link "$REPO/bin/agent-viewer" "$BIN_DIR/agent-viewer"
link "$REPO/bin/agent-viewer-convert-omp" "$BIN_DIR/agent-viewer-convert-omp"

case ":$PATH:" in *":$BIN_DIR:"*) ;; *) warn "$BIN_DIR is not on PATH" ;; esac

echo
if [ "$WARNINGS" -gt 0 ]; then echo "Finished with $WARNINGS warning(s)."; exit 1; fi
echo "Done. Start an agent with capture on:"
[ "$WANT_PI" = 1 ] && echo "  agent-viewer run pi"
[ "$WANT_OMP" = 1 ] && echo "  agent-viewer run omp"
[ "$WANT_CLAUDE" = 1 ] && echo "  agent-viewer run claude"
[ "$WANT_OPENCODE" = 1 ] && echo "  agent-viewer run opencode"
[ "$WANT_CODEX" = 1 ] && echo "  agent-viewer run codex   (sets up Codex's hooks on first run; trust them once with /hooks inside Codex)"
[ "$WANT_CURSOR" = 1 ] && echo "  agent-viewer run cursor  (starts the receiver; then use Cursor as usual)"
[ "$NOTE_CLAUDE" = 1 ] && echo "Claude Code is on PATH but not set up: ./install.sh --host claude (it changes Claude Code's own config)."
[ "$NOTE_OPENCODE" = 1 ] && echo "OpenCode is on PATH but not set up: ./install.sh --host opencode (it changes OpenCode's own config)."
echo "Then open the viewer: agent-viewer open"
echo "Import existing sessions: agent-viewer sync"
