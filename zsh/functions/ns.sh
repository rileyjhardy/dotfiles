#!/bin/bash

# ns - Development environment for Neighbor Solutions hs-backend, in Rex.
#
# Every hs-backend checkout (main or worktree) gets its own Rex session, so
# each one shows up in the sidebar with its agent's activity. The main
# checkout is session `ns`; worktrees are `ns-<suffix>`.
#
# The session is three tabs: an agent, the docker stack's boot and logs
# (what bin/dev does, minus the browser tab), and nvim on the checkout. Every
# run opens by asking which agent to put in the checkout — claude or codex —
# and the tab is labelled with whichever answer you gave. The stack is checked
# on every run too, so `ns` doubles as "make sure this checkout is up".
#
#   ns              # session for the checkout you're standing in (else main)
#   ns <suffix>     # session for ~/our-tech/hs-backend-<suffix>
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

# Asked first thing, before any Rex or docker work, so the answer is a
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

# The server tab carries the port in its label, so the sidebar answers "which
# port is this checkout on" without a trip through .env.local.
_ns_server_label() {
    echo "server :$(_ns_port "$1")"
}

_ns_wait_for_server() {
    local dir="${1:-$PWD}"
    local port code waited=0
    # The stack boots in its own tab alongside this wait rather than ahead of
    # it, so this budget has to cover a cold `compose up` as well as Rails.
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

# Sessions are keyed by label, so renaming one in the sidebar detaches it
# from nsl/nsc/nswtrm.
_ns_session_id() {
    rex ls --json 2>/dev/null |
        jq -r --arg l "$1" '.sessions[] | select(.label==$l) | .session_id' | head -1
}

# A tab whose label is NAME, or starts with "NAME " (the server tab is
# "server :<port>").
_ns_window_id() {
    local wid
    wid=$(rex window ls -s "$1" --json 2>/dev/null |
        jq -r --arg l "$2" '.windows[] | select(.label==$l or (.label|startswith($l + " "))) | .window_id' | head -1)
    [ -n "$wid" ] || return 1
    echo "$wid"
}

_ns_window_block() {
    rex session inspect "$1" --json |
        jq -er --arg w "$2" '.windows[] | select(.window_id==$w) |
            [.layers[] | select(.kind=="tiled") | .blocks[].block_id][0]'
}

_ns_tab_block() {
    local wid
    wid=$(_ns_window_id "$1" "$2") || return 1
    _ns_window_block "$1" "$wid"
}

# The checkout's agent tab, whichever agent it holds, as "<label> <window_id>".
_ns_agent_window() {
    rex window ls -s "$1" --json 2>/dev/null |
        jq -r '.windows[] | select(.label=="claude" or .label=="codex") | .label + " " + .window_id' | head -1
}

# True when the block is sitting at its shell prompt: the shell is the
# foreground process and no shell sits above it.
_ns_block_idle() {
    rex block call -s "$1" -b "$2" process 2>/dev/null |
        jq -e 'def sh: test("^-?(zsh|bash|sh|fish)$");
               (.foreground.name | sh) and ([.ancestors[].name | select(sh)] | length == 0)' >/dev/null
}

# Which agent a block is running, if any. Claude's process is named after its
# version, so argv0 is what identifies it.
_ns_block_agent() {
    rex block call -s "$1" -b "$2" process 2>/dev/null |
        jq -r '[.foreground.argv0, .foreground.name] | map(select(. != null) | split("/") | last) |
               map(select(. == "claude" or . == "codex")) | first // empty'
}

# Type a command at a block's shell prompt. Typed rather than run as the tab's
# own program so the shell survives the command and the tab can be put back to
# work by the next `ns`.
_ns_run() {
    rex send -s "$1" -b "$2" "$3" >/dev/null && rex send-key -s "$1" -b "$2" enter >/dev/null
}

_ns_new_tab() {
    rex window new -s "$1" "$2" -c "$3" --focus=false --json | jq -er '.block_ids[0]'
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

# A tab that's already busy is left alone; an idle one (tail interrupted, nvim
# quit, or restored as a bare shell) is put back to work. Never focused, since
# the agent is what you want to land on.
_ns_ensure_tab() {
    local sid="$1" name="$2" label="$3" dir="$4" cmd="$5" wid blk
    if wid=$(_ns_window_id "$sid" "$name"); then
        rex window rename -s "$sid" "$wid" "$label" >/dev/null
        blk=$(_ns_window_block "$sid" "$wid") || return 1
        _ns_block_idle "$sid" "$blk" || return 0
    else
        blk=$(_ns_new_tab "$sid" "$label" "$dir") || return 1
    fi
    _ns_run "$sid" "$blk" "$cmd"
}

_ns_open_server_tab() {
    _ns_ensure_tab "$1" server "$(_ns_server_label "$2")" "$2" "$(_ns_server_cmd "$2")"
}

_ns_open_code_tab() {
    _ns_ensure_tab "$1" code code "$2" nvim
}

# Open (or find) the session for a checkout and print its id.
#
# A checkout holds one agent, so an existing agent tab may be running the agent
# you didn't pick: idle, it is relaunched and relabelled; busy, it is left
# alone and the run stops, since the alternative is killing work in flight.
_ns_open() {
    local dir="$1" label="$2" agent="$3" sid resp blk wid tab_label running

    sid=$(_ns_session_id "$label")
    if [ -z "$sid" ]; then
        resp=$(rex new "$label" -c "$dir" --window "$agent" --json) || return 1
        sid=$(jq -er '.session_id' <<<"$resp") || return 1
        blk=$(jq -er '.initial_windows[0].block_ids[0]' <<<"$resp") || return 1
        _ns_run "$sid" "$blk" "$(_ns_agent_cmd "$agent" "$dir")"
        echo "$sid"
        return 0
    fi

    read -r tab_label wid < <(_ns_agent_window "$sid")
    if [ -z "$wid" ]; then
        blk=$(_ns_new_tab "$sid" "$agent" "$dir") || return 1
        _ns_run "$sid" "$blk" "$(_ns_agent_cmd "$agent" "$dir")"
        echo "$sid"
        return 0
    fi

    blk=$(_ns_window_block "$sid" "$wid") || return 1
    if _ns_block_idle "$sid" "$blk"; then
        _ns_run "$sid" "$blk" "$(_ns_agent_cmd "$agent" "$dir")"
        [ "$tab_label" = "$agent" ] || rex window rename -s "$sid" "$wid" "$agent" >/dev/null
        echo "ns: launched $agent." >&2
    else
        running=$(_ns_block_agent "$sid" "$blk")
        if [ "${running:-$tab_label}" != "$agent" ]; then
            echo "ns: ${running:-$tab_label} is busy in $label — quit it first." >&2
            return 1
        fi
    fi
    echo "$sid"
}

# Make a tab the session's active one, then ask the Rex app to show it. The app
# only takes that request with Remote Control on (Settings → General), so
# without it this says where the session is instead.
_ns_show() {
    local sid="$1" wid="$2" label="$3"
    [ -n "$wid" ] && rex focus -s "$sid" "$wid" >/dev/null 2>&1
    if ! rex do session.select session_id="$sid" ${wid:+window_id="$wid"} >/dev/null 2>&1; then
        echo "ns: '$label' is up in Rex. Turn on Remote Control in Rex's settings to jump there automatically."
    fi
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
    command -v rex >/dev/null 2>&1 || { echo "ns: rex is not installed" >&2; return 1; }
    command -v jq  >/dev/null 2>&1 || { echo "ns: jq is required" >&2; return 1; }

    local dir label agent sid tab_label agent_wid
    if ! dir=$(_ns_resolve_dir "$1") || [ -z "$dir" ]; then
        echo "ns: no hs-backend checkout matching '$1'" >&2
        return 1
    fi
    label=$(_ns_label "$(basename "$dir")")
    agent=$(_ns_pick_agent "$label") || return 1

    sid=$(_ns_open "$dir" "$label" "$agent") || return 1
    _ns_open_server_tab "$sid" "$dir" || return 1
    _ns_open_code_tab "$sid" "$dir" || return 1

    read -r tab_label agent_wid < <(_ns_agent_window "$sid")
    _ns_show "$sid" "$agent_wid" "$label"
}

_ns_session_for() {
    local dir label sid
    dir=$(_ns_resolve_dir "$1") || { echo "$2: no hs-backend checkout matching '$1'" >&2; return 1; }
    label=$(_ns_label "$(basename "$dir")")
    sid=$(_ns_session_id "$label")
    if [ -z "$sid" ]; then
        echo "$2: no Rex session for $(basename "$dir") — run ns first." >&2
        return 1
    fi
    echo "$dir $sid $label"
}

nsl() {
    local dir sid label wid
    read -r dir sid label < <(_ns_session_for "$1" nsl) || return 1
    _ns_open_server_tab "$sid" "$dir" || return 1
    wid=$(_ns_window_id "$sid" server) || return 1
    _ns_show "$sid" "$wid" "$label"
}

# A console is only wanted now and then, so it lives in a tab that closes
# itself when the command exits rather than in the session layout.
# --interactive because bin/run needs the PATH that .zshrc sets up.
nsc() {
    local dir sid label wid
    read -r dir sid label < <(_ns_session_for "$1" nsc) || return 1
    wid=$(rex window new -s "$sid" console -c "$dir" --interactive --json -- bin/run rails console |
        jq -r '.window_id') || return 1
    _ns_show "$sid" "$wid" "$label"
}

nsd() {
    local dir
    dir=$(_ns_resolve_dir "$1") || { echo "nsd: no hs-backend checkout matching '$1'" >&2; return 1; }
    (cd "$dir" && bin/compose stop)
}
