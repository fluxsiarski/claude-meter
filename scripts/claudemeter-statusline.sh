#!/bin/bash
# Claude Meter — status line + auto-push to GitHub Gist mailbox.
# 1) Reads the JSON packet Claude Code sends on stdin.
# 2) Prints a one-line meter (% used + time to reset) — fast, never blocks.
# 3) In the BACKGROUND, pushes the 4 numbers to the Gist, throttled
#    (only when something changed, or at most once every 5 min).

input=$(cat)
# Debug aid: set CLAUDEMETER_DEBUG=1 to keep a copy of the raw packet.
[ -n "$CLAUDEMETER_DEBUG" ] && printf '%s' "$input" > "$HOME/.claude/claudemeter-capture.json"

fmt_left() {
  local target="$1"
  [[ "$target" =~ ^[0-9]+$ ]] || { echo "?"; return; }
  local now diff; now=$(date +%s); diff=$(( target - now ))
  if [ "$diff" -le 0 ]; then echo "resetting"; else
    printf '%dh %dm' $(( diff / 3600 )) $(( (diff % 3600) / 60 ))
  fi
}

# ----- parse -----
five="n/a"; five_r=""; seven="n/a"; seven_r=""
if command -v jq >/dev/null 2>&1; then
  five=$(echo "$input"   | jq -r '.rate_limits.five_hour.used_percentage // "n/a"')
  five_r=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
  seven=$(echo "$input"  | jq -r '.rate_limits.seven_day.used_percentage // "n/a"')
  seven_r=$(echo "$input"| jq -r '.rate_limits.seven_day.resets_at // empty')
fi

# ----- print the status line (always, fast) -----
echo "ClaudeMeter ▸ session ${five}% (resets in $(fmt_left "$five_r")) · week ${seven}% (resets in $(fmt_left "$seven_r"))"

# ----- background auto-push to the Gist (throttled) -----
(
  gid=$(cat "$HOME/.claude/claudemeter-gist-id.txt" 2>/dev/null)
  [ -z "$gid" ] && exit 0
  command -v gh >/dev/null 2>&1 || exit 0
  command -v jq >/dev/null 2>&1 || exit 0
  # need valid numbers to push
  [[ "$five"  =~ ^[0-9]+(\.[0-9]+)?$ ]] || exit 0
  [[ "$seven" =~ ^[0-9]+(\.[0-9]+)?$ ]] || exit 0
  [[ "$five_r"  =~ ^[0-9]+$ ]] || exit 0
  [[ "$seven_r" =~ ^[0-9]+$ ]] || exit 0

  STATE="$HOME/.claude/claudemeter-last-push.txt"
  sig="${five}|${five_r}|${seven}|${seven_r}"
  now=$(date +%s)
  push=1
  if [ -f "$STATE" ]; then
    last_sig=$(cut -d' ' -f1 "$STATE"); last_ts=$(cut -d' ' -f2 "$STATE")
    [ "$sig" = "$last_sig" ] && [ $(( now - last_ts )) -lt 300 ] && push=0
  fi
  [ "$push" = "0" ] && exit 0

  # one pusher at a time — a hung network must not stack processes
  LOCK="$HOME/.claude/claudemeter-push.lock"
  mkdir "$LOCK" 2>/dev/null || exit 0
  trap 'rmdir "$LOCK" 2>/dev/null' EXIT

  payload=$(jq -n \
    --argjson sp "$five" --argjson sr "$five_r" \
    --argjson wp "$seven" --argjson wr "$seven_r" \
    --argjson up "$now" \
    '{session_pct:$sp, session_reset:$sr, week_pct:$wp, week_reset:$wr, updated_at:$up}')
  [ -n "$payload" ] || exit 0
  body=$(jq -n --arg c "$payload" '{files:{"claudemeter.json":{content:$c}}}')
  # perl alarm = hard 20s timeout (macOS has no `timeout` command)
  if echo "$body" | perl -e 'alarm 20; exec @ARGV' -- gh api -X PATCH "/gists/$gid" --input - >/dev/null 2>&1; then
    echo "$sig $now" > "$STATE"
  fi
) >/dev/null 2>&1 &
