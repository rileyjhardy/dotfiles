WEB_PORT=3000
[ ! -f .env.local ] || . ./.env.local
rex window new "server :$WEB_PORT" -c "$PWD" --focus=false --interactive --keep-open -- bin/dev >/dev/null
rex window new code -c "$PWD" --focus=false --interactive -- nvim >/dev/null
rex window new "$1" -c "$PWD" --interactive --keep-open -- zsh -ic '
  echo "Waiting for Rails on :$1 so the agent picks up the tidewave MCP server..."
  for _ in {1..150}; do
    curl -s -o /dev/null -m 2 "http://127.0.0.1:$1/tidewave/mcp" && break
    sleep 2
  done
  "$2"
  exec zsh -i' agent "$WEB_PORT" "$1" >/dev/null || exec zsh -i
