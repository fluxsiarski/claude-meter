#!/bin/bash
# Claude Meter — one-command Mac setup.
#
# Does everything the Mac side needs:
#   1. Creates your secret Gist "mailbox" (or reuses a valid one you already made).
#   2. Saves the gist id to ~/.claude/claudemeter-gist-id.txt (the pusher reads it there).
#   3. Writes Config.swift for the app AND the widget with your personal raw URL.
#   4. Installs the status-line pusher script to ~/.claude/.
#   5. Wires the statusLine into ~/.claude/settings.json (backing up the old file first).
#
# Needs: GitHub CLI (gh) + jq, both installed / logged in:  brew install gh jq && gh auth login
set -e

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CLAUDE_DIR="$HOME/.claude"
GID_FILE="$CLAUDE_DIR/claudemeter-gist-id.txt"

say()  { printf '\033[1;32m✔\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33m•\033[0m %s\n' "$1"; }
fail() { printf '\033[1;31m✘ %s\033[0m\n' "$1"; exit 1; }

command -v gh >/dev/null 2>&1 || fail "GitHub CLI missing. Run:  brew install gh"
command -v jq >/dev/null 2>&1 || fail "jq missing. Run:  brew install jq"
gh auth status >/dev/null 2>&1 || fail "Not logged in to GitHub. Run:  gh auth login"
mkdir -p "$CLAUDE_DIR"

# --- 1+2: the secret gist mailbox ---
gid=""
if [ -s "$GID_FILE" ]; then
  gid=$(tr -d '[:space:]' < "$GID_FILE")
  # Trust the saved id only if it looks like a gist id AND still exists under this login.
  if [[ "$gid" =~ ^[0-9a-f]{16,}$ ]] && gh api "/gists/$gid" -q .id >/dev/null 2>&1; then
    say "Reusing existing gist mailbox: $gid"
  else
    warn "Saved gist id is stale or unreachable — creating a fresh mailbox"
    gid=""
  fi
fi
if [ -z "$gid" ]; then
  seed=$(jq -n '{session_pct:0, session_reset:0, week_pct:0, week_reset:0, updated_at:0}')
  errfile=$(mktemp)
  gist_url=$(echo "$seed" | gh gist create --filename claudemeter.json --desc "Claude Meter mailbox" - 2>"$errfile") \
    || fail "Could not create the gist: $(tr -d '\n' < "$errfile")  (if it mentions scopes: gh auth refresh -s gist)"
  rm -f "$errfile"
  gid=$(basename "$gist_url")
  echo "$gid" > "$GID_FILE"
  say "Created secret gist mailbox: $gid"
fi

login=$(gh api user -q .login) || fail "Could not read your GitHub username"
raw_url="https://gist.githubusercontent.com/$login/$gid/raw/claudemeter.json"
say "Your phone's read-link: $raw_url"

# --- 3: Config.swift for both targets ---
for target in ClaudeMeter ClaudeMeterWidget; do
  sed "s|https://gist.githubusercontent.com/YOUR-USERNAME/YOUR-GIST-ID/raw/claudemeter.json|$raw_url|" \
    "$REPO/Config.swift.example" > "$REPO/$target/Config.swift"
  say "Wrote $target/Config.swift"
done

# --- 4: the status-line pusher ---
cp "$REPO/scripts/claudemeter-statusline.sh" "$CLAUDE_DIR/claudemeter-statusline.sh"
chmod +x "$CLAUDE_DIR/claudemeter-statusline.sh"
say "Installed $CLAUDE_DIR/claudemeter-statusline.sh"

# --- 5: wire it into Claude Code's settings ---
SETTINGS="$CLAUDE_DIR/settings.json"
CMD="$CLAUDE_DIR/claudemeter-statusline.sh"
if [ -f "$SETTINGS" ]; then
  if jq -e . "$SETTINGS" >/dev/null 2>&1; then
    cp "$SETTINGS" "$SETTINGS.bak-claudemeter"
    jq --arg cmd "$CMD" '.statusLine = {type:"command", command:$cmd}' "$SETTINGS.bak-claudemeter" > "$SETTINGS"
    say "Wired statusLine into settings.json (backup: settings.json.bak-claudemeter)"
  else
    warn "Your $SETTINGS isn't valid JSON — add this key inside the top-level { } yourself:"
    printf '  "statusLine": { "type": "command", "command": "%s" }\n' "$CMD"
  fi
else
  jq -n --arg cmd "$CMD" '{statusLine:{type:"command", command:$cmd}}' > "$SETTINGS"
  say "Created $SETTINGS with the statusLine"
fi

cat <<EOF

All set! Now use Claude Code once (any prompt — you'll see the meter line appear),
then check that your mailbox got mail:

  curl -s "$raw_url" | jq

Next: open ClaudeMeter.xcodeproj and follow "Part 2" in the README.
EOF
