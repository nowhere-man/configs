#!/usr/bin/env bash
# Three-line Grok Build status line. Requires Bash 3.2+ and jq; Git is optional.
# Foreground colors match ccstatusline colorLevel=2 (ANSI 256 colors).
# No Python. Temporary records cache Git for five seconds and advance idle time.
# cp -f .grok/statusline.sh ~/.grok/statusline.sh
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
    --version) printf 'Grok Build statusline 1.0.0\n'; exit 0 ;;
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
    def num:
      if type == "number" and . >= 0 and . <= 1e15 then floor else -1 end;
    .[0] | obj as $d |
    ($d.workspace | obj) as $w |
    (if ($w.current_dir | clean) != "" then $w.current_dir else $d.cwd end | clean),
    "git", ($w.branch | clean), ($d.session_id | clean), ($d.trigger | clean),
    (($d.cost | obj).total_duration_ms | num)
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
  IFS= read -r SESSION_ID
  IFS= read -r TRIGGER
  IFS= read -r REPORTED_MS
} <<< "$INFO"
if [ -z "$CWD" ]; then CWD="$PWD"; fi
if [ -z "$VCS_TYPE" ]; then VCS_TYPE=git; fi

# Timer runs reuse the last JSON. Save its observation time, not a new start
# time on every timer tick. State runs reset the anchor, including on resume.
ELAPSED_MS="$REPORTED_MS"
if [ "$REPORTED_MS" -ge 0 ] && [[ "$SESSION_ID" =~ ^[a-zA-Z0-9_-]{1,120}$ ]]; then
  CLOCK_DIR="${TMPDIR:-/tmp}/grok-statusline-${UID}"
  if { [ -d "$CLOCK_DIR" ] || mkdir -m 700 "$CLOCK_DIR" 2>/dev/null; } &&
     [ ! -L "$CLOCK_DIR" ] && [ -O "$CLOCK_DIR" ]; then
    CLOCK_FILE="$CLOCK_DIR/$PPID-$SESSION_ID.clock"
    NOW=$(date +%s)
    ANCHORED=false
    if [ "$TRIGGER" = refresh_interval ] && [ -f "$CLOCK_FILE" ]; then
      SAVED=$(cat "$CLOCK_FILE" 2>/dev/null || true)
      if [[ "$SAVED" =~ ^([0-9]+):([0-9]+)$ ]]; then
        OBSERVED_AT="${BASH_REMATCH[1]}" OBSERVED_MS="${BASH_REMATCH[2]}"
        if [ "$OBSERVED_MS" -eq "$REPORTED_MS" ] && [ "$NOW" -ge "$OBSERVED_AT" ]; then
          ELAPSED_MS=$((REPORTED_MS + (NOW - OBSERVED_AT) * 1000))
          ANCHORED=true
        fi
      fi
    fi
    if [ "$ANCHORED" = false ]; then
      if CLOCK_TMP=$(mktemp "$CLOCK_DIR/.clock.XXXXXX" 2>/dev/null); then
        printf '%s:%s\n' "$NOW" "$REPORTED_MS" > "$CLOCK_TMP"
        mv -f "$CLOCK_TMP" "$CLOCK_FILE" 2>/dev/null || rm -f "$CLOCK_TMP"
      fi
    fi
  fi
fi

# Five-second Git cache shared by these two standalone status-line scripts.
# Resolve .git without launching Git on cache hits; linked worktrees use their
# own HEAD/index. Explicit Git environment overrides bypass the cache.
git_cache_metadata() {
  local directory marker target stamps
  GIT_DIR_PATH="" GIT_CACHE_CWD="" GIT_HEAD_STAMP="" GIT_INDEX_STAMP=""
  [ -z "${GIT_DIR+x}${GIT_WORK_TREE+x}${GIT_COMMON_DIR+x}${GIT_INDEX_FILE+x}" ] || return 1
  GIT_CACHE_CWD=$(cd -- "$CWD" 2>/dev/null && pwd -P) || return 1
  directory="$GIT_CACHE_CWD"
  while :; do
    if [ -d "$directory/.git" ]; then
      target="$directory/.git"
      break
    elif [ -f "$directory/.git" ]; then
      marker=""
      IFS= read -r marker < "$directory/.git" || [ -n "$marker" ] || return 1
      case "$marker" in
        "gitdir: "*) target="${marker#gitdir: }" ;;
        *) return 1 ;;
      esac
      case "$target" in /*) ;; *) target="$directory/$target" ;; esac
      break
    fi
    [ "$directory" != / ] || return 1
    directory="${directory%/*}"
    [ -n "$directory" ] || directory=/
  done
  GIT_DIR_PATH=$(cd -- "$target" 2>/dev/null && pwd -P) || return 1
  [ -f "$GIT_DIR_PATH/HEAD" ] || return 1
  # BSD %Fm/%Fc retain fractional timestamps; inode/size catch replacements.
  case "$OSTYPE" in
    darwin*|*bsd*)
      stamps=$(stat -f '%d:%i:%z:%Fm:%Fc' "$GIT_DIR_PATH/HEAD" "$GIT_DIR_PATH/index" 2>/dev/null || true) ;;
    *)
      stamps=$(stat -c '%d:%i:%s:%y:%z' "$GIT_DIR_PATH/HEAD" "$GIT_DIR_PATH/index" 2>/dev/null || true) ;;
  esac
  [ -n "$stamps" ] || return 1
  GIT_HEAD_STAMP="${stamps%%$'\n'*}"
  GIT_INDEX_STAMP=""
  if [[ "$stamps" == *$'\n'* ]]; then GIT_INDEX_STAMP="${stamps#*$'\n'}"; fi
}

git_cache_read() {
  local version directory gitdir head_stamp index_stamp timestamp ref divergence inserted deleted end
  [ -f "$GIT_CACHE_FILE" ] && [ ! -L "$GIT_CACHE_FILE" ] && [ -O "$GIT_CACHE_FILE" ] || return 1
  {
    IFS= read -r version &&
    IFS= read -r directory &&
    IFS= read -r gitdir &&
    IFS= read -r head_stamp &&
    IFS= read -r index_stamp &&
    IFS= read -r timestamp &&
    IFS= read -r ref &&
    IFS= read -r divergence &&
    IFS= read -r inserted &&
    IFS= read -r deleted &&
    IFS= read -r end
  } < "$GIT_CACHE_FILE" || return 1
  [ "$version" = 1 ] && [ "$end" = end ] &&
    [ "$directory" = "$GIT_CACHE_CWD" ] && [ "$gitdir" = "$GIT_DIR_PATH" ] &&
    [ "$head_stamp" = "$GIT_HEAD_STAMP" ] && [ "$index_stamp" = "$GIT_INDEX_STAMP" ] || return 1
  [[ "$timestamp" =~ ^[0-9]{1,12}$ ]] &&
    [[ "$inserted" =~ ^[0-9]+$ ]] && [[ "$deleted" =~ ^[0-9]+$ ]] || return 1
  timestamp=$((10#$timestamp))
  [ "$GIT_CACHE_NOW" -ge "$timestamp" ] && [ "$((GIT_CACHE_NOW - timestamp))" -lt 5 ] || return 1
  BRANCH="$ref" DIVERGENCE="$divergence" INSERTED="$inserted" DELETED="$deleted"
}

git_cache_write() {
  local temporary old_directory old_head old_index
  [ -n "$GIT_CACHE_FILE" ] && [ -n "$INSERTED" ] && [ -n "$DELETED" ] || return 0
  old_directory="$GIT_DIR_PATH" old_head="$GIT_HEAD_STAMP" old_index="$GIT_INDEX_STAMP"
  # Do not cache a snapshot across a concurrent branch/index change.
  git_cache_metadata || return 0
  [ "$old_directory" = "$GIT_DIR_PATH" ] &&
    [ "$old_head" = "$GIT_HEAD_STAMP" ] && [ "$old_index" = "$GIT_INDEX_STAMP" ] || return 0
  temporary=$(mktemp "$GIT_CACHE_DIR/.git.XXXXXX" 2>/dev/null) || return 0
  if printf '%s\n' 1 "$GIT_CACHE_CWD" "$GIT_DIR_PATH" "$GIT_HEAD_STAMP" "$GIT_INDEX_STAMP" \
      "$GIT_CACHE_NOW" "$BRANCH" "$DIVERGENCE" "$INSERTED" "$DELETED" end > "$temporary" &&
      mv -f "$temporary" "$GIT_CACHE_FILE" 2>/dev/null; then
    return 0
  fi
  rm -f "$temporary" 2>/dev/null || true
}

# Bound fresh Git probes; never fetch or refresh the index.
git_call() {
  GIT_RESULT=""
  [ "$SECONDS" -ge "$GIT_DEADLINE" ] && return 1
  GIT_RESULT=$(GIT_OPTIONAL_LOCKS=0 run_bounded 1 git -C "$CWD" "$@" 2>/dev/null)
}
DIVERGENCE="" INSERTED="" DELETED=""
GIT_CACHE_FILE="" GIT_CACHE_HIT=false
if [ "$VCS_TYPE" = git ] && git_cache_metadata; then
  GIT_CACHE_DIR="${TMPDIR:-/tmp}/cli-statusline-git-${UID}"
  if { [ -d "$GIT_CACHE_DIR" ] || mkdir -m 700 "$GIT_CACHE_DIR" 2>/dev/null; } &&
      [ ! -L "$GIT_CACHE_DIR" ] && [ -O "$GIT_CACHE_DIR" ]; then
    # Verify full paths on read as well, so checksum collisions cannot mix repos.
    GIT_CACHE_KEY=$(printf '%s\n' "$GIT_CACHE_CWD" "$GIT_DIR_PATH" | cksum)
    GIT_CACHE_KEY="${GIT_CACHE_KEY%% *}"
    GIT_CACHE_FILE="$GIT_CACHE_DIR/git-$GIT_CACHE_KEY.cache"
    GIT_CACHE_NOW=$(date +%s)
    if git_cache_read; then GIT_CACHE_HIT=true; fi
  fi
fi
GIT_DEADLINE=$((SECONDS + 1))
if [ "$VCS_TYPE" = git ] && [ "$GIT_CACHE_HIT" = false ] &&
    git_call rev-parse --is-inside-work-tree && [ "$GIT_RESULT" = true ]; then
  # Local HEAD is authoritative; timer payloads can contain an old branch.
  BRANCH=""
  if git_call symbolic-ref --quiet --short HEAD; then BRANCH="$GIT_RESULT"
  elif git_call rev-parse --short HEAD; then BRANCH="$GIT_RESULT"; fi
  if git_call rev-list --left-right --count 'HEAD...@{upstream}'; then
    if [[ "$GIT_RESULT" =~ ^[0-9]+[[:space:]]+[0-9]+$ ]]; then
      read -r AHEAD BEHIND <<< "$GIT_RESULT"
      DIVERGENCE="↑$AHEAD"" ↓$BEHIND"
    fi
  fi
  # Match ccstatusline: sum staged and unstaged changes independently.
  # This also works before the first commit; binary/untracked files add no lines.
  CHANGES="" HAVE_CHANGES=false
  if git_call diff --no-ext-diff --no-textconv --cached --numstat --; then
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
    git_cache_write
  fi
fi

# jq handles numeric formatting and Unicode column widths in one render pass.
# ANSI is added after measuring text; separators never inherit field colors.
jq -sr --arg cwd "$CWD" --arg branch "$BRANCH" --arg divergence "$DIVERGENCE" \
  --arg inserted "$INSERTED" --arg deleted "$DELETED" \
  --arg override "$COLS_OVERRIDE" --arg columns "${COLUMNS:-}" --arg elapsed "$ELAPSED_MS" '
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
  def count:
    num(-1) | if . < 0 then "—" else human end;
  def duration:
    (. / 60000 | floor) as $minutes |
    if $minutes < 1 then "<1m"
    elif $minutes < 60 then ($minutes | tostring) + "m"
    elif $minutes % 60 == 0 then ($minutes / 60 | floor | tostring) + "hr"
    else ($minutes / 60 | floor | tostring) + "hr " +
      ($minutes % 60 | tostring) + "m" end;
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
  ($ctx.session_usage | obj) as $usage |
  (if ($m.id | clean) != "" then ($m.id | clean)
   elif ($m.display_name | clean) != "" then ($m.display_name | clean) else "—" end) as $model |
  # COLUMNS is the usable Grok row width; LINES may initially be 1.
  # Reserve room for ANSI sequences within the Grok 1024-character line limit.
  ([($override | tonumber? // 0), ($columns | tonumber? // 0), 80] |
    map(select(. > 0)) | .[0]) as $detected |
  ([([$detected, 800] | min), 2] | max | floor | . - 1) as $cols |
  ($cwd | clean) as $path |
  (if ($branch | clean) != "" then ($branch | clean) else "no git" end) as $ref |
  ([["⎇ " + $ref, "magenta"]] +
   (if $divergence != "" then [[$divergence, "cyan"]] else [] end) +
   (if $inserted != "" then [["+" + $inserted, "green"], ["-" + $deleted, "red"]] else [] end)) as $git |
  ($elapsed | tonumber? // -1) as $session_ms |
  (if $session_ms < 0 then ["Session: —"] else
    ["Session: " + ($session_ms | duration), ($session_ms | duration)] end) as $session |
  # All usage fields here are session-cumulative. Missing is different from zero.
  ($usage.cache_read_input_tokens | num(-1)) as $read |
  ($usage.cache_creation_input_tokens | num(-1)) as $created |
  (if $read < 0 or $created < 0 then -1 else $read + $created end) as $cached |
  (if $cached < 0 then "—"
   elif $cached == 0 then "0.0%"
   else ($read / $cached * 100 | decimal) + "%" end) as $hit |
  ($ctx.context_tokens | num(-1)) as $context_tokens |
  ($ctx.context_window_size | num(0)) as $limit |
  (if $context_tokens < 0 or $limit <= 0 then ["ctx N/A"] else
    # Use actual context occupancy, never cumulative billed input tokens.
    ([$context_tokens / $limit * 100, 100] | min) as $percentage |
    (($context_tokens | compact) + "/" + ($limit | compact) +
      " (" + ($percentage | round | tostring) + "%)") as $label |
    [($percentage | bar(16)) + " " + $label,
     ($percentage | bar(8)) + " " + $label, $label,
     ($percentage | round | tostring) + "%"] end) as $context |
  line($git; [$path, ($path | shorten(([$cols / 3 | floor, 12] | max); true)),
       ($path | split("/") | last | shorten(12; true))]; "cyan"; $cols),
  line([[$model, "brightCyan"],
        [(if (($d.effort | obj).level | clean) != "" then (($d.effort | obj).level | clean) else "—" end), "brightCyan"],
        [(if ($d.version | clean) != "" then "v" + ($d.version | clean | ltrimstr("v")) else "—" end), "brightBlack"]];
       $session; "brightMagenta"; $cols),
  line([["In: " + ($ctx.session_input_tokens | count), "brightBlue"],
        ["Out: " + ($ctx.session_output_tokens | count), "blue"],
        ["Cached: " + (if $cached < 0 then "—" else ($cached | human) end), "brightGreen"],
        ["Cache Hit: " + $hit, "green"]];
       $context; "brightMagenta"; $cols)
' <<< "$INPUT_JSON"
