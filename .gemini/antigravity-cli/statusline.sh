#!/usr/bin/env bash
# Three-line Antigravity status line. Requires Bash 3.2+ and jq; Git is optional.
# Foreground colors match ccstatusline colorLevel=2 (ANSI 256 colors).
# No Python or persistent cache files.
# cp -f .gemini/antigravity-cli/settings.json ~/.gemini/antigravity-cli/settings.json
# cp -f .gemini/antigravity-cli/statusline.sh ~/.gemini/antigravity-cli/statusline.sh
set -euo pipefail
export LC_NUMERIC=C

COLS_OVERRIDE=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --width)
      if [ "$#" -lt 2 ] || ! [[ "$2" =~ ^[0-9]+$ ]]; then
        printf 'Usage: %s [--width COLUMNS]\n' "$0" >&2; exit 2
      fi
      COLS_OVERRIDE="$2"; shift 2 ;;
    --version) printf 'Antigravity statusline 1.0.1\n'; exit 0 ;;
    --help|-h)
      printf 'Usage: %s [--width COLUMNS]\nReads CLI JSON from stdin and prints three lines.\n' "$0"
      exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
done

# GNU timeout if installed; bounded child/watcher fallback on macOS.
run_bounded() {
  local seconds="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$seconds" "$@"
    return $?
  fi
  "$@" <&0 &
  local target=$!
  (
    sleep "$seconds" &
    sleep_pid=$!
    trap 'kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM INT HUP
    wait "$sleep_pid" 2>/dev/null || exit 0
    kill -TERM "$target" 2>/dev/null || true
    sleep 0.1
    kill -KILL "$target" 2>/dev/null || true
  ) >/dev/null 2>&1 &
  local watcher=$! status
  if wait "$target" 2>/dev/null; then status=0; else status=$?; fi
  kill -TERM "$watcher" 2>/dev/null || true
  wait "$watcher" 2>/dev/null || true
  return "$status"
}

INPUT_JSON=$(run_bounded 1 head -c 1048576 2>/dev/null || true)
exec 0</dev/null
# Sanitize metadata before using it for Git commands.
parse_workspace() {
  jq -sr '
    def obj: if type == "object" then . else {} end;
    def clean:
      if type == "string" then
        gsub("\u001b\\[[0-?]*[ -/]*[@-~]"; "") | gsub("[\\p{Cc}\\p{Cf}]"; "")
      else "" end;
    .[0] | obj as $d |
    ($d.workspace | obj) as $w | ($d.vcs | obj) as $v |
    (if ($w.current_dir | clean) != "" then $w.current_dir else $d.cwd end | clean),
    ($v.type | clean), ($v.branch | clean), "end"
  ' <<< "$1"
}
if ! INFO=$(parse_workspace "$INPUT_JSON" 2>/dev/null); then
  INPUT_JSON='{}'
  INFO=$(parse_workspace "$INPUT_JSON")
fi
{
  IFS= read -r CWD
  IFS= read -r VCS_TYPE
  IFS= read -r BRANCH
} <<< "$INFO"
if [ -z "$CWD" ]; then CWD="$PWD"; fi
if [ -z "$VCS_TYPE" ]; then VCS_TYPE=git; fi

# Bound the combined Git probes; never fetch or refresh the index.
GIT_DEADLINE=$((SECONDS + 1))
git_call() {
  GIT_RESULT=""
  [ "$SECONDS" -ge "$GIT_DEADLINE" ] && return 1
  GIT_RESULT=$(GIT_OPTIONAL_LOCKS=0 run_bounded 1 git -C "$CWD" "$@" 2>/dev/null)
}
DIVERGENCE="" INSERTED="" DELETED=""
if [ "$VCS_TYPE" = git ] && git_call rev-parse --is-inside-work-tree && [ "$GIT_RESULT" = true ]; then
  if [ -z "$BRANCH" ] && git_call symbolic-ref --quiet --short HEAD; then BRANCH="$GIT_RESULT"; fi
  if [ -z "$BRANCH" ] && git_call rev-parse --short HEAD; then BRANCH="$GIT_RESULT"; fi
  if git_call rev-list --left-right --count 'HEAD...@{upstream}'; then
    if [[ "$GIT_RESULT" =~ ^[0-9]+[[:space:]]+[0-9]+$ ]]; then
      read -r AHEAD BEHIND <<< "$GIT_RESULT"
      DIVERGENCE="↑$AHEAD"" ↓$BEHIND"
    fi
  fi
  # Net tracked changes relative to HEAD include staged and unstaged changes.
  # Binary and untracked files do not contribute line counts.
  CHANGES="" HAVE_CHANGES=false
  if git_call diff --no-ext-diff --no-textconv --numstat HEAD --; then
    CHANGES="$GIT_RESULT"; HAVE_CHANGES=true
  elif git_call diff --no-ext-diff --no-textconv --cached --numstat --; then
    CHANGES="$GIT_RESULT"
    if git_call diff --no-ext-diff --no-textconv --numstat --; then
      CHANGES="$CHANGES"$'\n'"$GIT_RESULT"; HAVE_CHANGES=true
    fi
  fi
  if [ "$HAVE_CHANGES" = true ]; then
    INSERTED=0 DELETED=0
    while IFS=$'\t' read -r added removed filename; do
      if [[ "$added" =~ ^[0-9]+$ ]] && [[ "$removed" =~ ^[0-9]+$ ]]; then
        INSERTED=$((INSERTED + added)); DELETED=$((DELETED + removed))
      fi
    done <<< "$CHANGES"
  fi
fi

# jq handles numeric formatting and Unicode column widths in one render pass.
# ANSI is added after measuring text; separators never inherit field colors.
jq -sr --arg cwd "$CWD" --arg branch "$BRANCH" --arg divergence "$DIVERGENCE" \
  --arg inserted "$INSERTED" --arg deleted "$DELETED" \
  --arg override "$COLS_OVERRIDE" --arg columns "${COLUMNS:-}" '
  def obj: if type == "object" then . else {} end;
  def clean:
    if type == "string" then
      gsub("\u001b\\[[0-?]*[ -/]*[@-~]"; "") | gsub("[\\p{Cc}\\p{Cf}]"; "")
    else "" end;
  def num($fallback):
    if type == "number" and . >= 0 and . <= 1e15 then . else $fallback end;
  def human:
    floor | if . >= 999950 then
      (((. / 1000000 * 10 | round) / 10) | tostring) + "M"
    elif . >= 1000 then
      (((. / 1000 * 10 | round) / 10) | tostring) + "k"
    else tostring end;
  def compact:
    if . >= 999950 then human
    elif . >= 1000 then ((. / 1000 | round) | tostring) + "k"
    else (round | tostring) end;
  def pct: ((. * 10 | round) / 10) | tostring;
  def decimal:
    (. * 10 | round) as $n |
    (($n / 10 | floor | tostring) + "." + ($n % 10 | tostring));
  def char_width:
    if (. >= 768 and . <= 879) or (. >= 6832 and . <= 6911) or
       (. >= 7616 and . <= 7679) or (. >= 8400 and . <= 8447) or
       (. >= 65024 and . <= 65039) or (. >= 65056 and . <= 65071) then 0
    elif (. >= 4352 and . <= 4447) or . == 9001 or . == 9002 or
         (. >= 11904 and . <= 42191 and . != 12351) or
         (. >= 44032 and . <= 55203) or (. >= 63744 and . <= 64255) or
         (. >= 65040 and . <= 65049) or (. >= 65072 and . <= 65135) or
         (. >= 65280 and . <= 65376) or (. >= 65504 and . <= 65510) or
         (. >= 127744 and . <= 129791) or (. >= 131072 and . <= 262141) then 2
    else 1 end;
  def width: (explode | map(char_width) | add) // 0;
  def shorten($limit; $tail):
    if width <= $limit then .
    elif $limit <= 0 then ""
    else
      (explode | if $tail then reverse else . end) |
      reduce .[] as $c ({chars: [], size: 0, done: false};
        if .done or (.size + ($c | char_width) > $limit - 1) then .done = true
        else .chars += [$c] | .size += ($c | char_width) end) |
      .chars | if $tail then reverse | implode | "…" + . else implode + "…" end
    end;
  def paint($color):
    # These are ccstatusline palette entries, not terminal-theme ANSI 16 colors.
    ({red: 160, green: 70, blue: 26, magenta: 96, cyan: 30,
      brightBlack: 59, brightGreen: 155, brightBlue: 111,
      brightMagenta: 140, brightCyan: 80}[$color]) as $code |
    "\u001b[38;5;" + ($code | tostring) + "m" + . + "\u001b[39m";
  def fit($fields; $variants; $cols):
    ($fields | map(.[0]) | join(" | ") | width) as $left |
    ($variants | map(select(width <= $cols - $left - 2)) | .[0]) as $right |
    if $right != null then {fields: $fields, right: $right}
    elif ($fields | length) > 1 then fit($fields[:-1]; $variants; $cols)
    else
      ($variants[-1] | shorten(($cols / 2 | floor); true)) as $short |
      {fields: [[($fields[0][0] | shorten($cols - ($short | width) - 2; false)),
                 $fields[0][1]]], right: $short}
    end;
  def line($fields; $variants; $color; $cols):
    fit($fields; $variants; $cols) as $f |
    ($f.fields | map(.[0]) | join(" | ") | width) as $left |
    ([$cols - $left - ($f.right | width), 0] | max) as $gap |
    ($f.fields | map(.[1] as $c | .[0] | paint($c)) | join(" | " | paint("brightBlack"))) +
    (" " * $gap) + ($f.right | paint($color));
  def bar($size):
    (. * $size / 100 | round) as $filled |
    "[" + ("█" * $filled) + ("░" * ($size - $filled)) + "]";

  .[0] | obj as $d |
  ($d.model | obj) as $m | ($d.context_window | obj) as $ctx |
  ($ctx.current_usage | obj) as $usage |
  (if ($m.id | clean) != "" then ($m.id | clean)
   elif ($m.display_name | clean) != "" then ($m.display_name | clean) else "—" end) as $model |
  ([($override | tonumber? // 0), ($d.terminal_width | num(0)),
    ($columns | tonumber? // 0), 80] | map(select(. > 0)) | .[0]) as $detected |
  ([([$detected, 1000] | min), 2] | max | floor | . - 1) as $cols |
  ($cwd | clean) as $path |
  (if ($branch | clean) != "" then ($branch | clean) else "no git" end) as $ref |
  ([["⎇ " + $ref, "magenta"]] +
   (if $divergence != "" then [[$divergence, "cyan"]] else [] end) +
   (if $inserted != "" then [["+" + $inserted, "green"], ["-" + $deleted, "red"]] else [] end)) as $git |
  (if $model | test("claude|gpt|anthropic|openai|\\bo[134]\\b|3p"; "i")
   then "3p-5h" else "gemini-5h" end) as $bucket |
  (($d.quota | obj)[$bucket] | obj | .remaining_fraction | num(-1)) as $fraction |
  (if $fraction < 0 then ["5h N/A"] else
    ([$fraction, 1] | min | . * 100) as $remaining |
    ["5h " + ($remaining | bar(16)) + " " + ($remaining | pct) + "%",
     "5h " + ($remaining | bar(8)) + " " + ($remaining | pct) + "%",
     "5h " + ($remaining | pct) + "%"] end) as $quota |
  ($usage.cache_read_input_tokens | num(0)) as $read |
  ($usage.cache_creation_input_tokens | num(0)) as $created |
  ($read + $created) as $cached |
  (if $cached > 0 then $read / $cached * 100 else 0 end | decimal) as $hit |
  ($ctx.used_percentage | num(-1)) as $used |
  ($ctx.context_window_size | num(0)) as $limit |
  (if $used < 0 then ["ctx N/A"] else
    ([$used, 100] | min) as $percentage |
    ((if $limit > 0 then (($limit * $percentage / 100 | compact) +
       "/" + ($limit | compact) + " ") else "" end) +
       "(" + ($percentage | pct) + "%)") as $label |
    [($percentage | bar(16)) + " " + $label,
     ($percentage | bar(8)) + " " + $label, $label, ($percentage | pct) + "%"] end) as $context |
  line($git; [$path, ($path | shorten(([$cols / 3 | floor, 12] | max); true)),
       ($path | split("/") | last | shorten(12; true))]; "cyan"; $cols),
  line([[$model, "brightCyan"],
        [(if ($d.execution_mode | clean) != "" then ($d.execution_mode | clean) else "—" end), "brightCyan"],
        [(if ($d.version | clean) != "" then "v" + ($d.version | clean | ltrimstr("v")) else "—" end), "brightBlack"]];
       $quota; "brightMagenta"; $cols),
  line([["In: " + ($ctx.total_input_tokens | num(0) | human), "brightBlue"],
        ["Out: " + ($ctx.total_output_tokens | num(0) | human), "blue"],
        ["Cached: " + ($cached | human), "brightGreen"], ["Cache Hit: " + $hit + "%", "green"]];
       $context; "brightMagenta"; $cols)
' <<< "$INPUT_JSON"
