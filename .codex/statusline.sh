#!/usr/bin/env bash
# Three-line Codex status line. Requires Bash 3.2+ and jq; Git is optional.
# Foreground colors match ccstatusline colorLevel=2 (ANSI 256 colors).
# No Python. Temporary records cache Git for five seconds and advance idle time.
# Input is mapped from the Codex MCP status snapshot by statusline-mcp.sh.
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
    --version) printf 'Codex statusline 1.0.1\n'; exit 0 ;;
    --help|-h)
      printf 'Usage: %s [--width COLUMNS]\nReads CLI JSON from stdin and prints three lines.\n' "$0"
      exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
done

# Bash job control gives the command (including shell functions) its own group.
# One watcher bounds the entire operation; descendants cannot keep stdout open.
run_bounded() {
  local seconds="$1" monitor=false target watcher status
  shift
  case "$-" in *m*) monitor=true ;; esac
  set -m
  "$@" <&0 &
  target=$!
  if [ "$monitor" = false ]; then set +m; fi
  (
    sleep "$seconds" &
    sleep_pid=$!
    trap 'kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM INT HUP
    wait "$sleep_pid" 2>/dev/null || exit 0
    kill -TERM -- "-$target" 2>/dev/null || true
    sleep 0.1
    kill -KILL -- "-$target" 2>/dev/null || true
  ) >/dev/null 2>&1 &
  watcher=$!
  if wait "$target" 2>/dev/null; then status=0; else status=$?; fi
  # Also clean up children after a successful command, before cancelling its watcher.
  kill -KILL -- "-$target" 2>/dev/null || true
  kill -TERM "$watcher" 2>/dev/null || true
  wait "$watcher" 2>/dev/null || true
  return "$status"
}

INPUT_JSON=$(run_bounded 1 head -c 1048576 2>/dev/null || true)
exec 0</dev/null
STATUSLINE_NOW=""
# Keep filesystem paths verbatim. NUL-delimited records preserve tabs/newlines;
# only display metadata is sanitized. A filesystem path cannot contain NUL.
parse_workspace() {
  jq -sj '
    def obj: if type == "object" then . else {} end;
    def path:
      if type == "string" and (contains("\u0000") | not) then . else "" end;
    def clean:
      if type == "string" then
        .[:1024] | gsub("\u001b\\[[0-?]*[ -/]*[@-~]"; "") |
        gsub("(?![\u200c\u200d])[\\p{Cc}\\p{Cf}]"; "")
      else "" end;
    def num:
      if type == "number" and . >= 0 and . <= 1e15 then floor else -1 end;
    .[0] | obj as $d | ($d.workspace | obj) as $w |
    [(if ($w.current_dir | path) != "" then $w.current_dir else $d.cwd end | path),
     "git", ($w.branch | clean), ($d.session_id | clean), ($d.trigger | clean),
     (($d.cost | obj).total_duration_ms | num | tostring), "end"] |
    .[] + "\u0000"
  ' <<< "$1"
}
if ! {
  IFS= read -r -d '' CWD &&
  IFS= read -r -d '' VCS_TYPE &&
  IFS= read -r -d '' BRANCH &&
  IFS= read -r -d '' SESSION_ID &&
  IFS= read -r -d '' TRIGGER &&
  IFS= read -r -d '' REPORTED_MS &&
  IFS= read -r -d '' PARSE_END && [ "$PARSE_END" = end ]
} < <(parse_workspace "$INPUT_JSON" 2>/dev/null); then
  INPUT_JSON='{}'
  CWD="" VCS_TYPE=git BRANCH="" SESSION_ID="" TRIGGER="" REPORTED_MS=-1
fi
if [ -z "$CWD" ]; then CWD="$PWD"; fi
if [ -z "$VCS_TYPE" ]; then VCS_TYPE=git; fi

# Timer runs reuse the last JSON. Save its observation time, not a new start
# time on every timer tick. State runs reset the anchor, including on resume.
ELAPSED_MS="$REPORTED_MS"
if [ "$REPORTED_MS" -ge 0 ] && [[ "$SESSION_ID" =~ ^[a-zA-Z0-9_-]{1,120}$ ]]; then
  CLOCK_DIR="${TMPDIR:-/tmp}/codex-statusline-${UID}"
  if { [ -d "$CLOCK_DIR" ] || mkdir -m 700 "$CLOCK_DIR" 2>/dev/null; } &&
     [ ! -L "$CLOCK_DIR" ] && [ -O "$CLOCK_DIR" ]; then
    CLOCK_FILE="$CLOCK_DIR/$PPID-$SESSION_ID.clock"
    STATUSLINE_NOW=$(date +%s)
    ANCHORED=false
    if [ "$TRIGGER" = refresh_interval ] && [ -f "$CLOCK_FILE" ]; then
      SAVED=""
      IFS= read -r SAVED < "$CLOCK_FILE" || true
      if [[ "$SAVED" =~ ^([0-9]+):([0-9]+)$ ]]; then
        OBSERVED_AT="${BASH_REMATCH[1]}" OBSERVED_MS="${BASH_REMATCH[2]}"
        if [ "$OBSERVED_MS" -eq "$REPORTED_MS" ] && [ "$STATUSLINE_NOW" -ge "$OBSERVED_AT" ]; then
          ELAPSED_MS=$((REPORTED_MS + (STATUSLINE_NOW - OBSERVED_AT) * 1000))
          ANCHORED=true
        fi
      fi
    fi
    if [ "$ANCHORED" = false ]; then
      if CLOCK_TMP=$(mktemp "$CLOCK_DIR/.clock.XXXXXX" 2>/dev/null); then
        printf '%s:%s\n' "$STATUSLINE_NOW" "$REPORTED_MS" > "$CLOCK_TMP"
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
  GIT_CACHE_CWD=$(cd -- "$CWD" 2>/dev/null && pwd -P && printf '.') || return 1
  GIT_CACHE_CWD="${GIT_CACHE_CWD%$'\n.'}"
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
  GIT_DIR_PATH=$(cd -- "$target" 2>/dev/null && pwd -P && printf '.') || return 1
  GIT_DIR_PATH="${GIT_DIR_PATH%$'\n.'}"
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
  local version directory gitdir head_stamp index_stamp timestamp ref divergence inserted deleted cloud_inserted cloud_deleted end
  [ -f "$GIT_CACHE_FILE" ] && [ ! -L "$GIT_CACHE_FILE" ] && [ -O "$GIT_CACHE_FILE" ] || return 1
  {
    IFS= read -r -d '' version &&
    IFS= read -r -d '' directory &&
    IFS= read -r -d '' gitdir &&
    IFS= read -r -d '' head_stamp &&
    IFS= read -r -d '' index_stamp &&
    IFS= read -r -d '' timestamp &&
    IFS= read -r -d '' ref &&
    IFS= read -r -d '' divergence &&
    IFS= read -r -d '' inserted &&
    IFS= read -r -d '' deleted &&
    IFS= read -r -d '' cloud_inserted &&
    IFS= read -r -d '' cloud_deleted &&
    IFS= read -r -d '' end
  } < "$GIT_CACHE_FILE" || return 1
  [ "$version" = 3 ] && [ "$end" = end ] &&
    [ "$directory" = "$GIT_CACHE_CWD" ] && [ "$gitdir" = "$GIT_DIR_PATH" ] &&
    { [ "${1:-fresh}" = stale ] || { [ "$head_stamp" = "$GIT_HEAD_STAMP" ] && [ "$index_stamp" = "$GIT_INDEX_STAMP" ]; }; } || return 1
  [[ "$timestamp" =~ ^[0-9]{1,12}$ ]] &&
    [[ "$inserted" =~ ^[0-9]+$ ]] && [[ "$deleted" =~ ^[0-9]+$ ]] || return 1
  timestamp=$((10#$timestamp))
  local max_age=5
  if [ "${1:-fresh}" = stale ]; then max_age=300; fi
  [ "$GIT_CACHE_NOW" -ge "$timestamp" ] && [ "$((GIT_CACHE_NOW - timestamp))" -lt "$max_age" ] || return 1
  BRANCH="$ref" DIVERGENCE="$divergence" INSERTED="$inserted" DELETED="$deleted" CLOUD_INSERTED="$cloud_inserted" CLOUD_DELETED="$cloud_deleted"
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
  if printf '%s\0' 3 "$GIT_CACHE_CWD" "$GIT_DIR_PATH" "$GIT_HEAD_STAMP" "$GIT_INDEX_STAMP" \
      "$GIT_CACHE_NOW" "$BRANCH" "$DIVERGENCE" "$INSERTED" "$DELETED" "$CLOUD_INSERTED" "$CLOUD_DELETED" end > "$temporary" &&
      mv -f "$temporary" "$GIT_CACHE_FILE" 2>/dev/null; then
    return 0
  fi
  rm -f "$temporary" 2>/dev/null || true
}

# Stream completed fields so a slow probe leaves useful partial information.
# One timeout covers all Git commands and aggregation; never refresh the index.
collect_git() {
  local result reference probe_status=0 branch="" changes added removed filename inserted=0 deleted=0
  # One rev-parse discovers the worktree and normal branch. An unborn HEAD
  # returns nonzero but still reports "true" first, so retain that observation.
  result=$(git -C "$CWD" rev-parse --is-inside-work-tree --symbolic-full-name HEAD 2>/dev/null) || probe_status=$?
  if [ "${result%%$'\n'*}" != true ]; then
    printf 'absent\0'
    return 0
  fi
  printf 'available\0'
  reference="${result#*$'\n'}"
  if [ "$probe_status" -eq 0 ] && [[ "$reference" == refs/heads/* ]]; then
    branch="${reference#refs/heads/}"
  elif [ "$probe_status" -eq 0 ] && [ "$reference" = HEAD ]; then
    branch=$(git -C "$CWD" rev-parse --short HEAD 2>/dev/null) || branch=""
  elif result=$(git -C "$CWD" symbolic-ref --quiet --short HEAD 2>/dev/null); then
    branch="$result"
  elif result=$(git -C "$CWD" rev-parse --short HEAD 2>/dev/null); then
    branch="$result"
  fi
  printf 'branch\0%s\0' "$branch"
  if result=$(git -C "$CWD" rev-list --left-right --count 'HEAD...@{upstream}' 2>/dev/null) &&
      [[ "$result" =~ ^[0-9]+[[:space:]]+[0-9]+$ ]]; then
    local ahead behind
    read -r ahead behind <<< "$result"
    printf 'divergence\0↑%s ↓%s\0' "$ahead" "$behind"
  fi
  # Compare the final worktree to the fork point, excluding independent remote commits.
  local remote base cloud_added=0 cloud_removed=0 untracked=0 root path stats
  root=$(git -C "$CWD" rev-parse --show-toplevel 2>/dev/null) || return 0
  remote=$(git -C "$CWD" symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null) || remote=""
  if [ -z "$remote" ]; then
    for reference in refs/remotes/origin/main refs/remotes/origin/master; do
      if git -C "$CWD" rev-parse --verify "$reference^{commit}" >/dev/null 2>&1; then
        remote="$reference"; break
      fi
    done
  fi
  if [ -n "$remote" ] && base=$(git -C "$CWD" merge-base "$remote" HEAD 2>/dev/null); then
    # --no-index identifies binary files and counts a final line without a newline.
    while IFS= read -r -d '' path; do
      [ -f "$root/$path" ] && [ ! -L "$root/$path" ] || continue
      probe_status=0
      stats=$(git diff --no-index --no-ext-diff --no-textconv --numstat -- /dev/null "$root/$path" 2>/dev/null) || probe_status=$?
      [ "$probe_status" -le 1 ] || return 0
      IFS=$'\t' read -r added removed filename <<< "$stats"
      if [[ "$added" =~ ^[0-9]+$ ]]; then untracked=$((untracked + added)); fi
    done < <(git -C "$root" ls-files --others --exclude-standard -z)
    if stats=$(git -C "$root" diff --no-ext-diff --no-textconv --numstat "$base" -- 2>/dev/null); then
      while IFS=$'\t' read -r added removed filename; do
        if [[ "$added" =~ ^[0-9]+$ ]] && [[ "$removed" =~ ^[0-9]+$ ]]; then
          cloud_added=$((cloud_added + added)); cloud_removed=$((cloud_removed + removed))
        fi
      done <<< "$stats"
      printf 'cloud\0%s\0%s\0' "$((cloud_added + untracked))" "$cloud_removed"
    fi
  fi

  # Sum staged and unstaged changes independently, including an unborn HEAD.
  # Binary and untracked files contribute no lines; external diffs are disabled.
  changes=$(git -C "$CWD" diff --no-ext-diff --no-textconv --cached --numstat -- 2>/dev/null) || return 0
  result=$(git -C "$CWD" diff --no-ext-diff --no-textconv --numstat -- 2>/dev/null) || return 0
  changes="$changes"$'\n'"$result"
  while IFS=$'\t' read -r added removed filename; do
    if [[ "$added" =~ ^[0-9]+$ ]] && [[ "$removed" =~ ^[0-9]+$ ]]; then
      inserted=$((inserted + added)); deleted=$((deleted + removed))
    fi
  done <<< "$changes"
  printf 'changes\0%s\0%s\0' "$inserted" "$deleted"
}

DIVERGENCE="" INSERTED="" DELETED="" CLOUD_INSERTED="" CLOUD_DELETED=""
GIT_STATUS=absent
if [ "$VCS_TYPE" = git ]; then GIT_STATUS=unknown; fi
GIT_CACHE_FILE="" GIT_CACHE_HIT=false
if [ "$VCS_TYPE" = git ] && git_cache_metadata; then
  GIT_CACHE_DIR="${TMPDIR:-/tmp}/cli-statusline-git-${UID}"
  if { [ -d "$GIT_CACHE_DIR" ] || mkdir -m 700 "$GIT_CACHE_DIR" 2>/dev/null; } &&
      [ ! -L "$GIT_CACHE_DIR" ] && [ -O "$GIT_CACHE_DIR" ]; then
    # Verify full paths on read as well, so checksum collisions cannot mix repos.
    GIT_CACHE_KEY=$(printf '%s\n' "$GIT_CACHE_CWD" "$GIT_DIR_PATH" | cksum)
    GIT_CACHE_KEY="${GIT_CACHE_KEY%% *}"
    GIT_CACHE_FILE="$GIT_CACHE_DIR/codex-v3-$GIT_CACHE_KEY.cache"
    GIT_CACHE_NOW="$STATUSLINE_NOW"
    if [ -z "$GIT_CACHE_NOW" ]; then GIT_CACHE_NOW=$(date +%s); fi
    if git_cache_read; then GIT_CACHE_HIT=true; GIT_STATUS=available; fi
  fi
fi
# Failed probes back off for five seconds; retain the last complete snapshot.
# shortcut: stale values may be up to five minutes old while Git remains slow.
GIT_RETRY=false
if [ -n "$GIT_CACHE_FILE" ] && [ -f "$GIT_CACHE_FILE.retry" ] &&
   [ ! -L "$GIT_CACHE_FILE.retry" ] && [ -O "$GIT_CACHE_FILE.retry" ]; then
  retry_at=""
  IFS= read -r retry_at < "$GIT_CACHE_FILE.retry" || true
  if [[ "$retry_at" =~ ^[0-9]{1,12}$ ]] &&
     [ "$GIT_CACHE_NOW" -ge "$retry_at" ] && [ "$((GIT_CACHE_NOW - retry_at))" -lt 5 ]; then
    GIT_RETRY=true
  fi
fi
if [ "$VCS_TYPE" = git ] && [ "$GIT_CACHE_HIT" = false ]; then
  if git_cache_read stale; then GIT_STATUS=available; fi
fi
if [ "$VCS_TYPE" = git ] && [ "$GIT_CACHE_HIT" = false ] && [ "$GIT_RETRY" = false ]; then
  GIT_COMPLETE=false
  while IFS= read -r -d '' field; do
    case "$field" in
      absent) GIT_STATUS=absent; BRANCH="" ;;
      available) GIT_STATUS=available; BRANCH="" ;;
      branch) IFS= read -r -d '' BRANCH || break ;;
      divergence) IFS= read -r -d '' DIVERGENCE || break ;;
      cloud)
        if IFS= read -r -d '' added && IFS= read -r -d '' removed; then
          CLOUD_INSERTED="$added" CLOUD_DELETED="$removed"
        fi ;;
      changes)
        # Publish/cache counts only after both diff queries finished.
        if IFS= read -r -d '' added && IFS= read -r -d '' removed; then
          INSERTED="$added" DELETED="$removed" GIT_COMPLETE=true
        fi ;;
    esac
  done < <(GIT_OPTIONAL_LOCKS=0 run_bounded 0.55 collect_git 2>/dev/null || true)
  if [ "$GIT_COMPLETE" = true ]; then
    git_cache_write
    if [ -n "$GIT_CACHE_FILE" ]; then rm -f "$GIT_CACHE_FILE.retry"; fi
  elif [ -n "$GIT_CACHE_FILE" ]; then
    if retry_tmp=$(mktemp "$GIT_CACHE_DIR/.retry.XXXXXX" 2>/dev/null); then
      printf '%s\n' "$GIT_CACHE_NOW" > "$retry_tmp"
      mv -f "$retry_tmp" "$GIT_CACHE_FILE.retry" 2>/dev/null || rm -f "$retry_tmp"
    fi
  fi
fi

# jq handles numeric formatting and Unicode column widths in one render pass.
# ANSI is added after measuring text; separators never inherit field colors.
jq -sr --arg cwd "$CWD" --arg git_status "$GIT_STATUS" --arg branch "$BRANCH" --arg divergence "$DIVERGENCE" \
  --arg inserted "$INSERTED" --arg deleted "$DELETED" \
  --arg cloud_inserted "$CLOUD_INSERTED" --arg cloud_deleted "$CLOUD_DELETED" \
  --arg override "$COLS_OVERRIDE" --arg columns "${COLUMNS:-}" --arg elapsed "$ELAPSED_MS" '
  def obj: if type == "object" then . else {} end;
  def clean:
    if type == "string" then
      (if length > 1024 then .[:1023] + "…" else . end) |
      gsub("\u001b\\[[0-?]*[ -/]*[@-~]"; "") |
      gsub("(?![\u200c\u200d])[\\p{Cc}\\p{Cf}]"; "")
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
    if . == 8204 or . == 8205 or (. >= 127995 and . <= 127999) or
       (. >= 768 and . <= 879) or (. >= 6832 and . <= 6911) or
       (. >= 7616 and . <= 7679) or (. >= 8400 and . <= 8447) or
       (. >= 65024 and . <= 65039) or (. >= 65056 and . <= 65071) then 0
    elif (. >= 4352 and . <= 4447) or . == 9001 or . == 9002 or
         (. >= 11904 and . <= 42191 and . != 12351) or
         (. >= 44032 and . <= 55203) or (. >= 63744 and . <= 64255) or
         (. >= 65040 and . <= 65049) or (. >= 65072 and . <= 65135) or
         (. >= 65280 and . <= 65376) or (. >= 65504 and . <= 65510) or
         (. >= 127744 and . <= 129791) or (. >= 131072 and . <= 262141) then 2
    else 1 end;
  # Printable ASCII needs no codepoint table. Joiners/modifiers add no columns;
  # an emoji joined to another emoji shares its two-column cell.
  def width:
    if test("^[ -~]*$") then length
    elif contains("\u200d") then
      reduce explode[] as $c ({size: 0, emoji: false, joined: false};
        ($c | char_width) as $w |
        if $c == 8205 then .joined = .emoji
        elif $w == 0 then .
        else
          ($c >= 127744 and $c <= 129791) as $emoji |
          .size += (if .joined and $emoji then 0 else $w end) |
          .emoji = $emoji | .joined = false
        end) | .size
    else (explode | map(char_width) | add) // 0 end;
  def shorten_chars($limit; $tail; $characters):
    length as $original |
    (if $original > $characters then
       if $tail then .[-$characters:] else .[:$characters] end
     else . end) |
    if $limit <= 0 or $characters <= 0 then ""
    elif $original <= $characters and width <= $limit then .
    else
      (explode | if $tail then reverse else . end) |
      reduce .[] as $c ({chars: [], size: 0, done: false};
        if .done or (.chars | length) >= $characters - 1 or
            (.size + ($c | char_width) > $limit - 1) then .done = true
        else .chars += [$c] | .size += ($c | char_width) end) |
      .chars | if $tail then reverse | implode | "…" + . else implode + "…" end
    end;
  def shorten($limit; $tail): shorten_chars($limit; $tail; 1024);
  def paint($color):
    ({red: 160, green: 70, blue: 26, magenta: 96, cyan: 30,
      brightBlack: 59, brightGreen: 155, brightBlue: 111,
      brightMagenta: 140, brightCyan: 80,
      yellow: 178, orange: 208, white: 231}[$color]) as $code |
    "\u001b[38;5;" + ($code | tostring) + "m" + . + "\u001b[39m";
  def measure($color): . as $text | {text: $text, width: width, painted: paint($color)};
  def git_counts($symbol; $added; $removed):
    ($symbol + " +" + $added + " -" + $removed) as $text |
    {text: $text, width: ($text | width), color: "brightBlack",
     painted: (($symbol | paint("brightBlack")) + " " +
       ("+" + $added | paint("green")) + " " + ("-" + $removed | paint("red")))};
  def left_width: (map(.width) | add) + ((length - 1) * 3);
  def left_text: map(.painted) | join(" | " | paint("brightBlack"));
  # Candidates/fields are measured once. Enforce both columns and the complete
  # 1024-character output budget, including spaces, separators and ANSI escapes.
  def fit($fields; $variants; $cols):
    ($fields | left_width) as $left |
    ($fields | left_text | length) as $characters |
    (first($variants[] |
      select(.width <= $cols - $left - 2 and
        $characters + (.painted | length) + 2 <= 1024)) // null) as $right |
    if $right != null then {fields: $fields, right: $right}
    elif ($fields | length) > 1 then fit($fields[:-1]; $variants; $cols)
    else
      ($variants[-1].text | shorten_chars(($cols / 2 | floor); true; 480) |
        measure($variants[-1].color)) as $short |
      ($fields[0].text | shorten_chars($cols - $short.width - 2; false;
        1024 - ($short.painted | length) - ("" | paint($fields[0].color) | length) - 2) |
        measure($fields[0].color)) as $field |
      {fields: [$field], right: $short}
    end;
  def line($fields; $variants; $color; $cols):
    fit(($fields | map(if type == "object" then . else (.[1] as $c | .[0] | measure($c) + {color: $c}) end));
        ($variants | map(measure($color) + {color: $color})); $cols) as $f |
    ($f.fields | left_text) as $left |
    ([$cols - ($f.fields | left_width) - $f.right.width,
      1024 - ($left | length) - ($f.right.painted | length)] | min | if . < 0 then 0 else . end) as $gap |
    $left + (" " * $gap) + $f.right.painted;
  def bar($size):
    (. * $size / 100 | round) as $filled |
    "[" + ("█" * $filled) + ("░" * ($size - $filled)) + "]";

  .[0] | obj as $d |
  ($d.model | obj) as $m | ($d.context_window | obj) as $ctx |
  ($ctx.session_usage | obj) as $usage |
  (if ($m.id | clean) != "" then ($m.id | clean)
   elif ($m.display_name | clean) != "" then ($m.display_name | clean) else "—" end) as $model |
  # COLUMNS is the usable Codex row width; LINES may initially be 1.
  # Reserve room for ANSI sequences within the Codex 1024-character line limit.
  ([($override | tonumber? // 0), ($columns | tonumber? // 0), 80] |
    map(select(. > 0)) | .[0]) as $detected |
  ([([$detected, 800] | min), 2] | max | floor | . - 1) as $cols |
  ($cwd | if length > 1024 then "…" + .[-1023:] else . end | clean) as $path |
  (if ($branch | clean) != "" then ($branch | clean) elif $git_status == "absent" then "no git" else "git ?" end) as $ref |
  ([["⎇ " + $ref, "brightGreen"]] +
   (if $divergence != "" then [[$divergence, "cyan"]] else [] end) +
   (if $inserted != "" then [git_counts("✎"; $inserted; $deleted)] else [] end) +
   (if $cloud_inserted != "" then [git_counts("Δ"; $cloud_inserted; $cloud_deleted)]
    else [["Δ —", "brightBlack"]] end)) as $git |
  ($elapsed | tonumber? // -1) as $session_ms |
  (if $session_ms < 0 then ["Session: —"] else
    ["Session: " + ($session_ms | duration), ($session_ms | duration)] end) as $session |
  # All usage fields here are session-cumulative. Missing is different from zero.
  ($usage.cache_read_input_tokens | num(-1)) as $read |
  ($usage.cache_creation_input_tokens | num(-1)) as $created |
  (if $read < 0 or $created < 0 then -1 else $read + $created end) as $cached |
  (if $cached < 0 then "—"
   elif $cached == 0 then "0.0%"
   elif ($ctx.session_input_tokens | num(0)) <= 0 then "—"
   else ($read / $ctx.session_input_tokens * 100 | decimal) + "%" end) as $hit |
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
  line([[(($d.provider | clean) | if . == "" then "—" else . end), "brightBlack"],
        [$model, "cyan"],
        [(if (($d.effort | obj).level | clean) != "" then (($d.effort | obj).level | clean) else "—" end), "brightGreen"],
        [(($d.run_state | clean) | if . == "" then "—" else . end), "yellow"],
        [(($d.approval_policy | clean) | if . == "" then "—" else . end), "brightBlack"],
        [(($d.permission | clean) | if . == "" then "—" else . end), "brightMagenta"],
        [(if ($d.version | clean) != "" then "v" + ($d.version | clean | ltrimstr("v")) else "—" end), "brightBlack"]];
       $session; "brightMagenta"; $cols),
  line([["In: " + ($ctx.session_input_tokens | count), "brightBlue"],
        ["Out: " + ($ctx.session_output_tokens | count), "blue"],
        ["Cached: " + (if $cached < 0 then "—" else ($cached | human) end), "green"],
        ["Hit: " + $hit, "brightGreen"]];
       $context; "blue"; $cols)
' <<< "$INPUT_JSON"
