#!/bin/bash

# ns - Development environment for Neighbor Solutions hs-backend, in Herdr.
#
# Every hs-backend checkout (main or worktree) gets one Herdr workspace inside
# the single persistent Herdr session, so all of them share one window and
# their agents roll up in the sidebar with idle/working/blocked state.
# The main checkout is workspace `ns`; worktrees are `ns-<suffix>`.
#
# The workspace is three tabs: an agent, the docker stack's boot and logs
# (what bin/dev does, minus the browser tab), and nvim on the checkout. Every
# run opens by asking which agent to put in the checkout — claude or codex —
# and the tab is labelled with whichever answer you gave. The stack is checked
# on every run too, so `ns` doubles as "make sure this checkout is up". Run
# from inside the checkout, it consumes the pane you ran it from.
#
#   ns              # workspace for the checkout you're standing in (else main)
#   ns <suffix>     # workspace for ~/our-tech/hs-backend-<suffix>
#   NS_AGENT=codex ns   # skip the prompt (also how nswt passes its answer)
#   nsl             # jump to the server tab
#   nsc             # rails console in a throwaway tab
#   nsd             # stop the checkout's docker stack

_ns_checkout_dir() {
    local toplevel
    if toplevel=$(git rev-parse --show-toplevel 2>/dev/null) && \
       [[ "$(basename "$toplevel")" == hs-backend* ]]; then
        echo "$toplevel"
        return 0
    fi
    return 1
}

_ns_label() {
    local checkout_name="$1"
    if [ "$checkout_name" = "hs-backend" ]; then
        echo "ns"
    else
        echo "ns-${checkout_name#hs-backend-}"
    fi
}

# The agents a checkout's tab can hold. The tab is labelled with the agent in
# it, so this set is also how every later run recognises that tab.
_ns_known_agent() {
    case "$1" in
        claude|codex) return 0 ;;
        *) return 1 ;;
    esac
}

# Asked first thing, before any Herdr or docker work, so the answer is a
# follow-up to the command you just typed rather than something that interrupts
# a wall of output. NS_AGENT skips the prompt, as does a non-interactive shell.
_ns_pick_agent() {
    local label="$1" agent
    if [ -n "${NS_AGENT:-}" ]; then
        agent="$NS_AGENT"
    elif [ ! -t 0 ]; then
        agent=claude
    elif command -v gum >/dev/null 2>&1; then
        agent=$(gum choose --header "ns: agent for $label" --height 2 claude codex) || return 1
    else
        printf 'ns: agent for %s — [c]laude / co[d]ex? (c) ' "$label" >&2
        local reply
        read -r reply
        case "$reply" in
            d*|co*) agent=codex ;;
            *) agent=claude ;;
        esac
    fi
    if ! _ns_known_agent "$agent"; then
        echo "ns: unknown agent '$agent' — claude or codex" >&2
        return 1
    fi
    echo "$agent"
}

# bin/setup-worktree assigns every checkout its own port block; main keeps the
# default. This is the only place that reads it, so callers say :port, not env.
_ns_port() {
    local port
    port="$(awk -F= '/^WEB_PORT=/{print $2; exit}' "$1/.env.local" 2>/dev/null)"
    echo "${port:-3000}"
}

# Herdr renders workspace metadata in the sidebar (see $port in the
# ui.sidebar.spaces rows), which is where the port is looked up rather than in
# the checkout's .env.local. Metadata is display-only and lives in the running
# server, so it is re-reported on every entry point rather than set once.
_ns_report_port() {
    herdr workspace report-metadata "$1" --source ns --token "port=:$(_ns_port "$2")" >/dev/null 2>&1
}

_ns_wait_for_server() {
    local dir="${1:-$PWD}"
    local port code waited=0
    # The stack now boots in its own tab alongside this wait rather than ahead
    # of it, so this budget has to cover a cold `compose up` as well as Rails.
    local timeout=600

    port="$(_ns_port "$dir")"

    # Both agents connect their MCP servers once, at startup, and never retry —
    # so launching one alongside bin/dev means tidewave is always missing (it is
    # configured for both by the checkout's bin/write-mcp-config). Docker
    # publishes the host port before Rails finishes booting, so poll for a real
    # HTTP response rather than an open socket.
    echo "ns: waiting for Rails on :$port so the agent picks up the tidewave MCP server..."
    while true; do
        code="$(curl -s -o /dev/null -m 2 -w '%{http_code}' "http://localhost:$port/tidewave/mcp" 2>/dev/null)"
        [ "$code" != "000" ] && break
        if [ "$waited" -ge "$timeout" ]; then
            echo "ns: no response after ${timeout}s — starting the agent without tidewave." >&2
            return 1
        fi
        sleep 2
        waited=$((waited + 2))
    done
    echo "ns: Rails is up on :$port (HTTP $code)."
}

# NS_CLAUDE_ARGS / NS_CODEX_ARGS are baked into the launch, e.g.
# NS_CLAUDE_ARGS="--resume <id>" ns foo.
_ns_agent_cmd() {
    case "$1" in
        claude) printf '_ns_wait_for_server "%s"; claude %s' "$2" "${NS_CLAUDE_ARGS:-}" ;;
        codex)  printf '_ns_wait_for_server "%s"; codex %s'  "$2" "${NS_CODEX_ARGS:-}" ;;
    esac
}

_ns_server_ready() {
    herdr workspace list >/dev/null 2>&1
}

# Claude Code marks every process it spawns as a child session, and claude
# sessions started under a server carrying that marker stop saving their
# transcripts — so the markers are stripped in case `ns` runs from inside one.
_ns_ensure_server() {
    _ns_server_ready && return 0
    echo "ns: starting the Herdr server..."
    (nohup env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION -u CLAUDE_CODE_SESSION_ID \
        -u CLAUDE_EFFORT herdr server >/dev/null 2>&1 &)
    local waited=0
    until _ns_server_ready; do
        if [ "$waited" -ge 20 ]; then
            echo "ns: Herdr server did not come up." >&2
            return 1
        fi
        sleep 0.5
        waited=$((waited + 1))
    done
}

# The workspace for a checkout, keyed by path rather than label so a rename in
# the sidebar doesn't break nsl/nsc/nswtrm. Herdr reports which worktrees of
# the repo are open and as what.
_ns_workspace_id() {
    local dir
    dir="$(cd "$1" && pwd -P)" || return 1
    herdr worktree list --cwd "$dir" 2>/dev/null |
        jq -r --arg p "$dir" '.result.worktrees[] | select(.path==$p) | .open_workspace_id // empty' | head -1
}

# The tab with the given label in a workspace, and its first pane.
_ns_tab_id() {
    local tab
    tab=$(herdr tab list --workspace "$1" |
        jq -r --arg l "$2" '.result.tabs[] | select(.label==$l) | .tab_id' | head -1)
    [ -n "$tab" ] || return 1
    echo "$tab"
}

_ns_pane_in_tab() {
    herdr pane list --workspace "$1" |
        jq -er --arg t "$2" '[.result.panes[] | select(.tab_id==$t)][0].pane_id'
}

_ns_tab_pane() {
    local tab
    tab=$(_ns_tab_id "$1" "$2") || return 1
    _ns_pane_in_tab "$1" "$tab"
}

# The checkout's agent tab, whichever agent it holds, as "<label> <tab_id>".
_ns_agent_tab() {
    herdr tab list --workspace "$1" |
        jq -r '.result.tabs[] | select(.label=="claude" or .label=="codex") | .label + " " + .tab_id' | head -1
}

# True when the pane is sitting at its shell prompt with nothing in the foreground.
_ns_pane_idle() {
    herdr pane process-info --pane "$1" 2>/dev/null |
        jq -e '.result.process_info | .foreground_processes[0].pid == .shell_pid' >/dev/null
}

# Which agent a pane is running, if any. Herdr's own agent_status only says
# whether it found one, and a tab is labelled after the agent in it, so the
# foreground process name is what distinguishes them.
_ns_pane_agent() {
    herdr pane process-info --pane "$1" 2>/dev/null |
        jq -r '[.result.process_info.foreground_processes[].name] |
               map(select(. == "claude" or . == "codex")) | first // empty'
}

_ns_stack_up() {
    [ -n "$(cd "$1" && bin/compose ps --status running -q web 2>/dev/null)" ]
}

# What the server tab runs. The stack is brought up detached and then tailed,
# which makes the tab a view rather than the owner: interrupting the tail, or
# closing the tab, leaves the containers running, and `nsd` remains the only
# way to stop them. yarn install is what keeps JS packages current without a
# re-setup. A web container that died without cleaning up leaves a pid file
# that makes Puma refuse to boot, so that goes first.
_ns_server_cmd() {
    if _ns_stack_up "$1"; then
        printf 'bin/compose logs --follow --tail 200'
    else
        printf 'rm -f tmp/pids/server.pid; bin/run yarn install --frozen-lockfile --network-timeout 1000 && bin/compose up -d && bin/compose logs --follow --tail 200'
    fi
}

# The stack gets a tab of its own so a slow boot or a failed one is in front of
# you instead of behind `nsl`. Idempotent the same way the agent tab is: a
# pane that's already tailing is left alone, and an idle one — tail interrupted,
# or the pane restored as a bare shell after a server restart — is put back to
# work. Never focused, since the agent is what you want to land on.
_ns_open_server_tab() {
    local ws="$1" dir="$2" pane resp
    if pane=$(_ns_tab_pane "$ws" server); then
        _ns_pane_idle "$pane" || return 0
    else
        resp=$(herdr tab create --workspace "$ws" --cwd "$dir" --label server --no-focus)
        pane=$(jq -er '.result.root_pane.pane_id' <<<"$resp") || return 1
    fi
    herdr pane run "$pane" "$(_ns_server_cmd "$dir")" >/dev/null
}

# nvim on the checkout, for the reading and hand-editing that happens either
# side of the agent's work. Same idempotence as the server tab — a live nvim is
# left alone, an idle pane (quit, or restored bare after a server restart) is
# put back to work — and never focused, since the agent is the landing tab.
_ns_open_code_tab() {
    local ws="$1" dir="$2" pane resp
    if pane=$(_ns_tab_pane "$ws" code); then
        _ns_pane_idle "$pane" || return 0
    else
        resp=$(herdr tab create --workspace "$ws" --cwd "$dir" --label code --no-focus)
        pane=$(jq -er '.result.root_pane.pane_id' <<<"$resp") || return 1
    fi
    herdr pane run "$pane" nvim >/dev/null
}

# Run a command in a tab that closes itself when the command exits.
_ns_transient_tab() {
    local ws="$1" label="$2" cmd="$3" dir="$4" resp pane
    resp=$(herdr tab create --workspace "$ws" --cwd "$dir" --label "$label" --focus)
    pane=$(jq -er '.result.root_pane.pane_id' <<<"$resp") || return 1
    herdr pane run "$pane" "$cmd; exit" >/dev/null
}

# Open (or find) the workspace for a checkout and print its id. Binding the
# workspace to the git worktree puts the branch and dirty state in the sidebar,
# and makes the checkout path the key, so this is idempotent. Herdr insists on
# being pointed at the main repo, and labels workspaces it creates on its own
# (the parent for a repo's worktrees) after the repo, hence the rename.
#
# A checkout holds one agent, so an existing agent tab may be running the agent
# you didn't pick: idle, it is relaunched and relabelled; busy, it is left
# alone and the run stops, since the alternative is killing work in flight.
_ns_open() {
    local dir="$1" label="$2" agent="$3" ws repo_root resp pane tab tab_label running

    repo_root=$(git -C "$dir" worktree list --porcelain | awk 'NR==1{sub(/^worktree /,""); print}')
    resp=$(herdr worktree open --cwd "$repo_root" --path "$dir" --label "$label" --no-focus)
    if ! ws=$(jq -er '.result.workspace.workspace_id' <<<"$resp"); then
        echo "ns: herdr worktree open failed: $(jq -r '.error.message // .' <<<"$resp")" >&2
        return 1
    fi
    herdr workspace rename "$ws" "$label" >/dev/null 2>&1

    read -r tab_label tab < <(_ns_agent_tab "$ws")
    if [ -n "$tab" ]; then
        pane=$(_ns_pane_in_tab "$ws" "$tab")
        if _ns_pane_idle "$pane"; then
            herdr pane run "$pane" "$(_ns_agent_cmd "$agent" "$dir")" >/dev/null
            [ "$tab_label" = "$agent" ] || herdr tab rename "$tab" "$agent" >/dev/null
            echo "ns: launched $agent." >&2
        elif [ "$tab_label" != "$agent" ]; then
            echo "ns: $tab_label is busy in $label — quit it first." >&2
            return 1
        fi
        herdr tab focus "$tab" >/dev/null 2>&1
        echo "$ws"
        return 0
    fi

    # Herdr hands back an existing workspace whenever one of its panes is
    # already sitting inside the checkout — the parent it made for the repo,
    # a scratch workspace someone cd'd into, or the very shell running `ns`
    # (nswt cd's into the new worktree first). If that pane is busy, the agent
    # gets a tab of its own beside it; if what's busy is already an agent, its
    # tab just gets that agent's label so the next run finds it.
    pane=$(jq -r '.result.root_pane.pane_id' <<<"$resp")
    tab=$(jq -r '.result.tab.tab_id' <<<"$resp")
    if [ "$(jq -r '.result.already_open' <<<"$resp")" = true ] && ! _ns_pane_idle "$pane"; then
        running=$(_ns_pane_agent "$pane")
        if [ -n "$running" ]; then
            herdr tab rename "$tab" "$running" >/dev/null
            if [ "$running" != "$agent" ]; then
                echo "ns: $running is busy in $label — quit it first." >&2
                return 1
            fi
            herdr tab focus "$tab" >/dev/null 2>&1
            echo "$ws"
            return 0
        fi
        resp=$(herdr tab create --workspace "$ws" --cwd "$dir" --label "$agent" --no-focus)
        pane=$(jq -er '.result.root_pane.pane_id' <<<"$resp") || return 1
        tab=$(jq -r '.result.tab.tab_id' <<<"$resp")
    else
        herdr tab rename "$tab" "$agent" >/dev/null
    fi
    herdr pane run "$pane" "$(_ns_agent_cmd "$agent" "$dir")" >/dev/null
    herdr tab focus "$tab" >/dev/null 2>&1
    echo "$ws"
}

_ns_client_attached() {
    pgrep -f '^(\S*/)?herdr( --session \S+)?$' >/dev/null
}

# Herdr has no way to raise its own client window, and the window is not
# addressable by the pid of anything `ns` can see — but the client titles it
# "<host>: <focused workspace>", so the label is the handle. Anything this
# can't reach (another terminal, a background Ghostty tab, no accessibility
# permission, not macOS) fails, and the caller says where the workspace went
# instead of moving you there.
_ns_raise_client() {
    [ "$(uname -s)" = Darwin ] || return 1
    local label="$1" tries=0
    # `workspace focus` returns before the client has retitled its window.
    while [ "$tries" -lt 5 ]; do
        if osascript - "$label" >/dev/null 2>&1 <<'APPLESCRIPT'
on run argv
    tell application "System Events" to tell process "ghostty"
        repeat with w in (every window)
            if title of w ends with (": " & item 1 of argv) then
                perform action "AXRaise" of w
                set frontmost to true
                return
            end if
        end repeat
    end tell
    error "no Herdr window showing that workspace"
end run
APPLESCRIPT
        then
            return 0
        fi
        sleep 0.2
        tries=$((tries + 1))
    done
    return 1
}

# Focus the workspace, then make sure a Herdr window is showing it: reuse an
# attached client if there is one, otherwise attach in this terminal.
_ns_attach() {
    local ws="$1" label="$2"
    herdr workspace focus "$ws" >/dev/null 2>&1
    if [ "${HERDR_ENV:-}" = 1 ]; then
        return 0
    fi
    if _ns_client_attached; then
        _ns_raise_client "$label" && return 0
        echo "ns: '$label' is up in your Herdr window."
        return 0
    fi
    herdr
}

# `herdr worktree open` adopts whatever pane is already sitting in the checkout,
# and for `nswt` — or any `cd <checkout> && ns` — that pane is the shell running
# `ns`. It's busy by definition (it's mid-`ns`), so the agent and the stack each
# get a tab of their own and the launching shell is left behind as a third. It
# was only ever the thing that typed `ns`, so it goes. Bailing out on anything
# unexpected keeps this from eating a pane that has its own reason to exist: a
# caller in some other workspace, or one that herdr turned into an agent/server
# tab rather than leaving behind. `pane close` rather than `tab close` so a
# split with real work in it loses only the shell that called.
_ns_close_launcher_pane() {
    local ws="$1" agent_tab="$2" server_tab="$3" code_tab="$4"
    [ -n "${HERDR_PANE_ID:-}" ] && [ -n "${HERDR_TAB_ID:-}" ] || return 0
    [ "${HERDR_WORKSPACE_ID:-}" = "$ws" ] || return 0
    [ -n "$agent_tab" ] || return 0
    [ "$HERDR_TAB_ID" = "$agent_tab" ] && return 0
    [ "$HERDR_TAB_ID" = "${server_tab:-}" ] && return 0
    [ "$HERDR_TAB_ID" = "${code_tab:-}" ] && return 0
    herdr pane close "$HERDR_PANE_ID" >/dev/null
}

_ns_resolve_dir() {
    local target="$1"
    if [ -z "$target" ]; then
        _ns_checkout_dir || echo "$HOME/our-tech/hs-backend"
    elif [ -d "$target" ]; then
        (cd "$target" && _ns_checkout_dir)
    elif [ -d "$HOME/our-tech/hs-backend-${target//\//-}" ]; then
        echo "$HOME/our-tech/hs-backend-${target//\//-}"
    else
        return 1
    fi
}

ns() {
    command -v herdr >/dev/null 2>&1 || { echo "ns: herdr is not installed" >&2; return 1; }
    command -v jq    >/dev/null 2>&1 || { echo "ns: jq is required" >&2; return 1; }

    local dir label agent ws
    if ! dir=$(_ns_resolve_dir "$1") || [ -z "$dir" ]; then
        echo "ns: no hs-backend checkout matching '$1'" >&2
        return 1
    fi
    label=$(_ns_label "$(basename "$dir")")
    agent=$(_ns_pick_agent "$label") || return 1

    _ns_ensure_server || return 1
    ws=$(_ns_open "$dir" "$label" "$agent") || return 1
    _ns_report_port "$ws" "$dir"
    _ns_open_server_tab "$ws" "$dir" || return 1
    _ns_open_code_tab "$ws" "$dir" || return 1

    # Resolved before the close, since the close takes this shell with it.
    local agent_tab server_tab code_tab
    agent_tab=$(_ns_tab_id "$ws" "$agent")
    server_tab=$(_ns_tab_id "$ws" server)
    code_tab=$(_ns_tab_id "$ws" code)

    _ns_attach "$ws" "$label"
    _ns_close_launcher_pane "$ws" "$agent_tab" "$server_tab" "$code_tab"
}

_ns_workspace_for() {
    local dir ws
    dir=$(_ns_resolve_dir "$1") || { echo "$2: no hs-backend checkout matching '$1'" >&2; return 1; }
    ws=$(_ns_workspace_id "$dir")
    if [ -z "$ws" ]; then
        echo "$2: no Herdr workspace for $(basename "$dir") — run ns first." >&2
        return 1
    fi
    _ns_report_port "$ws" "$dir"
    echo "$dir $ws"
}

# The stack has a permanent tab now, so this only brings it into view —
# creating it for workspaces opened before that tab existed.
nsl() {
    local dir ws tab
    read -r dir ws < <(_ns_workspace_for "$1" nsl) || return 1
    _ns_open_server_tab "$ws" "$dir" || return 1
    tab=$(_ns_tab_id "$ws" server) || return 1
    herdr tab focus "$tab" >/dev/null
}

# A console is only wanted now and then, so it lives in a tab that closes
# itself when the command exits rather than in the workspace layout.
nsc() {
    local dir ws
    read -r dir ws < <(_ns_workspace_for "$1" nsc) || return 1
    _ns_transient_tab "$ws" console "bin/run rails console" "$dir"
}

nsd() {
    local dir
    dir=$(_ns_resolve_dir "$1") || { echo "nsd: no hs-backend checkout matching '$1'" >&2; return 1; }
    (cd "$dir" && bin/compose stop)
}
