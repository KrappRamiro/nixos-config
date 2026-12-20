#!/usr/bin/env bash
# Claude Code status line: two rows. Row 1 is repo identity (repo, branch, git
# state, lines changed, model). Row 2 is context and rate limits. Row 3 is token
# totals and cache hit rate. Each section after the repo is labeled in uppercase.
# Adapted from https://gist.github.com/AKCodez/ffb420ba6a7662b5c3dda2edce7783de
# Claude Code pipes session JSON on stdin and renders whatever is printed on stdout.

input=$(cat)

# ── Colors ──
YELLOW='\033[33m'
GREEN='\033[32m'
RED='\033[31m'
CYAN='\033[36m'
MAGENTA='\033[35m'
BLUE='\033[34m'
DIM='\033[2m'
BOLD='\033[1m'
RESET='\033[0m'

# ── Truecolor helper ──
rgb() { printf '\033[38;2;%d;%d;%dm' "$1" "$2" "$3"; }

# Color for a percentage: green below 70, yellow 70-89, red 90+
pct_color_for() {
  if [ "$1" -ge 90 ]; then printf '%s' "$RED"
  elif [ "$1" -ge 70 ]; then printf '%s' "$YELLOW"
  else printf '%s' "$GREEN"; fi
}

# Token count as 950, 15.2k, or 1.3M
fmt_tokens() {
  local n=$1
  if [ "$n" -ge 1000000 ]; then printf '%d.%dM' $(( n / 1000000 )) $(( n % 1000000 / 100000 ))
  elif [ "$n" -ge 1000 ]; then printf '%d.%dk' $(( n / 1000 )) $(( n % 1000 / 100 ))
  else printf '%d' "$n"; fi
}

# ── Parse JSON fields ──
model=$(echo "$input" | jq -r '.model.display_name // "Unknown"')
used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
lines_add=$(echo "$input" | jq -r '.cost.total_lines_added // 0')
lines_del=$(echo "$input" | jq -r '.cost.total_lines_removed // 0')
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // ""')
total_in=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
total_out=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')
cur_in=$(echo "$input" | jq -r '.context_window.current_usage.input_tokens // 0')
cache_read=$(echo "$input" | jq -r '.context_window.current_usage.cache_read_input_tokens // 0')
cache_write=$(echo "$input" | jq -r '.context_window.current_usage.cache_creation_input_tokens // 0')
five_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
five_reset=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
week_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')

# ── Git info ──
branch=""
repo=""
git_state=""
if [ -n "$cwd" ]; then
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null || true)
  repo=$(basename "$(git -C "$cwd" --no-optional-locks rev-parse --show-toplevel 2>/dev/null || true)" 2>/dev/null)

  # Porcelain lines: col 1 = staged, col 2 = unstaged, "??" = untracked
  staged=0; modified=0; untracked=0
  while IFS= read -r line; do
    case "${line:0:2}" in
      '??') untracked=$(( untracked + 1 )) ;;
      *)
        [ "${line:0:1}" != " " ] && staged=$(( staged + 1 ))
        [ "${line:1:1}" != " " ] && modified=$(( modified + 1 ))
        ;;
    esac
  done < <(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)

  [ "$staged" -gt 0 ] && git_state="${git_state} ${GREEN}+${staged}${RESET}"
  [ "$modified" -gt 0 ] && git_state="${git_state} ${YELLOW}~${modified}${RESET}"
  [ "$untracked" -gt 0 ] && git_state="${git_state} ${DIM}?${untracked}${RESET}"
fi

# ── Context bar: RGB gradient, full blocks only ──
BAR_WIDTH=20

if [ -n "$used" ]; then
  used_int=$(printf '%.0f' "$used")

  # Round to nearest block
  filled=$(( (used_int * BAR_WIDTH + 50) / 100 ))

  bar=""
  for (( i=0; i<BAR_WIDTH; i++ )); do
    pos=$(( i * 100 / (BAR_WIDTH - 1) ))

    # green (0,200,80) -> yellow (220,200,0) -> red (220,40,20)
    if [ "$pos" -le 50 ]; then
      r=$(( 220 * pos / 50 ))
      g=200
      b=$(( 80 - 80 * pos / 50 ))
    else
      adj=$(( pos - 50 ))
      r=220
      g=$(( 200 - 160 * adj / 50 ))
      b=$(( 20 * adj / 50 ))
    fi

    if [ "$i" -lt "$filled" ]; then
      bar="${bar}$(rgb $r $g $b)█"
    else
      bar="${bar}$(rgb 60 60 60)░"
    fi
  done
  bar="${bar}${RESET}"

  if [ "$used_int" -ge 90 ]; then status_emoji="🚨"
  elif [ "$used_int" -ge 70 ]; then status_emoji="🔥"
  elif [ "$used_int" -ge 20 ]; then status_emoji="⚡"
  else status_emoji="🟢"; fi

  ctx_part="CONTEXT ${status_emoji} ${bar} $(pct_color_for "$used_int")${used_int}%${RESET}"
else
  ctx_part="CONTEXT 🟢 $(rgb 60 60 60)░░░░░░░░░░░░░░░░░░░░${RESET} --%"
fi

# ── Rate limits (Pro/Max only; absent until the first API response, and
# while a window's reset time has passed). Show "--" so the row keeps its shape.
if [ -n "$five_pct" ]; then
  five_int=$(printf '%.0f' "$five_pct")
  rate_part="5H USAGE $(pct_color_for "$five_int")${five_int}%${RESET}"
  if [ -n "$five_reset" ]; then
    left=$(( five_reset - $(date +%s) ))
    [ "$left" -lt 0 ] && left=0
    rate_part="${rate_part} ${DIM}($(( left / 3600 ))h$(( left % 3600 / 60 ))m)${RESET}"
  fi
else
  rate_part="5H USAGE ${DIM}--${RESET}"
fi
if [ -n "$week_pct" ]; then
  week_int=$(printf '%.0f' "$week_pct")
  rate_part="${rate_part} ${DIM}|${RESET} 7D USAGE $(pct_color_for "$week_int")${week_int}%${RESET}"
else
  rate_part="${rate_part} ${DIM}|${RESET} 7D USAGE ${DIM}--${RESET}"
fi

# ── Token breakdown ──
# Session totals for in/out. Cache hit rate uses the last API call: cache reads
# over all input-side tokens (fresh input + cache writes + cache reads).
tokens_part="${BLUE}TOKENS IN $(fmt_tokens "$total_in") | TOKENS OUT $(fmt_tokens "$total_out")${RESET}"
cache_total=$(( cur_in + cache_write + cache_read ))
if [ "$cache_total" -gt 0 ]; then
  hit=$(( cache_read * 100 / cache_total ))
  tokens_part="${tokens_part} ${DIM}|${RESET} ${BLUE}CACHE HIT ${hit}% (READ $(fmt_tokens "$cache_read"), WRITE $(fmt_tokens "$cache_write"))${RESET}"
fi

# ── Lines changed this session ──
velocity="LINES CHANGED ${GREEN}+${lines_add}${RESET} ${RED}-${lines_del}${RESET}"

# ── Row 1: identity, git, lines changed, model ──
row1=""
[ -n "$repo" ] && row1="${BOLD}${YELLOW}${repo}${RESET}"
[ -n "$branch" ] && row1="${row1:+$row1 }${BOLD}${CYAN}🌿 (${branch})${RESET}${git_state}"
[ -n "$row1" ] && row1="${row1} ${DIM}|${RESET} "
row1="${row1}${velocity} ${DIM}|${RESET} ${MAGENTA}🤖 ${model}${RESET}"

# ── Row 2: context and rate limits ──
row2="${ctx_part} ${DIM}|${RESET} ${rate_part}"

# ── Row 3: token totals and cache ──
row3="${tokens_part}"

printf '%b\n%b\n%b' "$row1" "$row2" "$row3"
