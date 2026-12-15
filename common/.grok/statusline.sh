#!/bin/bash
# Grok Build status line, using the ccstatusline 256-color palette.
# 1. Git branch, ahead/behind, staged and unstaged line changes, model, reasoning effort, working directory.
# 2. Current turn elapsed time, cumulative API wait, session elapsed time.
# 3. Input tokens, output tokens, cached tokens, cache hit rate, context usage.
# The last item of each row is right-aligned. Requires jq and timeout.
set -eo pipefail

git_snapshot() {
  GIT_OPTIONAL_LOCKS=0 timeout -k 0.05s 0.45s /bin/bash -c '
    cd -- "$1" || exit 1
    status=$(git status --porcelain=v2 --branch --untracked-files=no) || exit 1
    branch= oid= ab= n=0
    while IFS= read -r line && [ "$n" -lt 4 ]; do
      n=$((n + 1))
      case $line in
        "# branch.head "*) branch=${line#"# branch.head "} ;;
        "# branch.ab "*) ab=${line#"# branch.ab "} ;;
        "# branch.oid "*) oid=${line#"# branch.oid "} ;;
      esac
    done <<< "$status"
    case $branch in
      "(detached)") branch=${oid:0:7} ;;
    esac
    upstream=
    if [ -n "$ab" ]; then
      ahead=${ab%% *}; behind=${ab##* }
      upstream=$(printf "%s\t%s" "${ahead#+}" "${behind#-}")
    fi
    # A clean tree lists nothing but the "#" header lines, so the diff would be
    # empty and its cost can be skipped.
    dirty=0
    while IFS= read -r entry; do
      case $entry in
        "#"*) ;;
        *) dirty=1; break ;;
      esac
    done <<< "$status"
    if [ "$dirty" -eq 0 ]; then
      stats=$(printf "0\t0")
    else
      # One diff against HEAD covers staged and unstaged changes; a repository
      # without a commit has no HEAD, so fall back to the two separate diffs.
      counts=$(git diff HEAD --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat -- 2>/dev/null) ||
        counts=$({ git diff --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat --;
                   git diff --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat --cached --; } 2>/dev/null)
      stats=$(printf "%s\n" "$counts" | awk '\''$1 != "-" && NF >= 2 { a += $1; r += $2 }
        END { printf "%.0f\t%.0f", a, r }'\'')
    fi
    printf "%s\n%s\n%s\n" "$branch" "$upstream" "$stats"
  ' statusline-git "$1" 2>/dev/null
}

IFS= read -r -d '' input || true
# Grok hides the row when stdout is empty; exit cleanly rather than fail when
# a call arrives without a payload.
[ -n "$input" ] || exit 0
# Pull the four fields by pattern instead of starting jq on every call. The
# payload is one machine-generated object, so each key appears once; jq stays
# as the fallback when a field is not where this expects it.
json_string() {
  [[ $1 =~ \"$2\"[[:space:]]*:[[:space:]]*\"(([^\"\\]|\\.)*)\" ]] || return 1
  printf '%s' "${BASH_REMATCH[1]}"
}
json_number() {
  [[ $1 =~ \"$2\"[[:space:]]*:[[:space:]]*(-?[0-9]+) ]] || return 1
  printf '%s' "${BASH_REMATCH[1]}"
}
read_fields() {
  cwd=$(json_string "$input" current_dir) || return 1
  session=$(json_string "$input" session_id) || return 1
  trigger=$(json_string "$input" trigger) || return 1
  elapsed=$(json_number "$input" total_duration_ms) || elapsed=''
  return 0
}
if ! read_fields; then
  {
    IFS= read -r -d '' cwd
    IFS= read -r -d '' session
    IFS= read -r -d '' trigger
    IFS= read -r -d '' elapsed
  } < <(jq -j '.workspace.current_dir, "\u0000", .session_id, "\u0000", .trigger, "\u0000", (.cost.total_duration_ms // ""), "\u0000"' <<< "$input")
fi
columns=${COLUMNS:-80}
now=$(date +%s)
cache_dir="${TMPDIR:-/tmp}/grok-footer-$UID"
# One cache file per session; its header carries the layout, so a resize or a
# directory change invalidates it without hashing anything.
session=${session//[^A-Za-z0-9._-]/_}
[ -n "$session" ] || session=default
cache="$cache_dir/$session"
# Grok also calls on state changes. Reuse the footer between refreshes.
attached=''
if [ -r "$cache" ]; then
  IFS= read -r -d '' cached < "$cache" || true
  header=${cached%%$'\n'*}
  footer=${cached#*$'\n'}
  updated=${header%%$'\t'*}; rest=${header#*$'\t'}
  saved_elapsed=${rest%%$'\t'*}; rest=${rest#*$'\t'}
  saved_attached=${rest%%$'\t'*}; rest=${rest#*$'\t'}
  saved_cwd=${rest%%$'\t'*}; saved_columns=${rest#*$'\t'}
  if [ "$trigger" != refresh_interval ] && [ "$saved_cwd" = "$cwd" ] &&
     [ "$saved_columns" = "$columns" ] && [[ $updated =~ ^[0-9]+$ ]] &&
     [ "$((now - updated))" -lt 30 ]; then
    printf '%s' "$footer"
    exit 0
  fi
  # Timer calls reuse the last state payload. Keep its original time anchor.
  if [ "$trigger" = refresh_interval ] && [ "$elapsed" = "$saved_elapsed" ]; then
    attached=$saved_attached
  fi
fi
if [ -n "$elapsed" ]; then
  attached=${attached:-$((now - elapsed / 1000))}
  session_seconds=$((now - attached))
else
  session_seconds=''
fi

git=$(git_snapshot "$cwd") || git=''
output=$(jq -r --arg cwd "$cwd" --argjson columns "$columns" --arg git "$git" --arg elapsed "$session_seconds" --argjson now "$now" '
def paint($color): "\u001b[38;5;\($color)m" + . + "\u001b[39m";
def clean: gsub("[\u0000-\u001f\u007f-\u009f]"; " ");
# shortcut: approximate common CJK and emoji widths for terminal alignment.
def width:
  [scan("\\X") | if test("[\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}\\p{Bopomofo}\\p{Emoji_Presentation}　-〿！-｠￠-￦\ufe0f\u20e3]") then 2
    elif test("^[\\p{M}\\p{Cf}]+$") then 0 else 1 end] | add // 0;
def row($left; $right; $color; $columns):
  ($left | join(" | ") | gsub("\u001b\\[[0-9;]+m"; "") | width) as $used |
  ([$columns - $used - ($right | width), 1] | max) as $gap |
  ($left | join(" | " | paint(59))) + (" " * $gap) + ($right | paint($color));
def count:
  if . == null then "—"
  elif . >= 1e6 then ((. / 1e5 | round) / 10 | tostring) + "M"
  elif . >= 1e3 then ((. / 100 | round) / 10 | tostring) + "k"
  else tostring end;
def bar:
  (. * 16 / 100 | round) as $filled |
  "[\("█" * $filled)\("░" * (16 - $filled))]";
def context($percentage; $tokens; $limit):
  ($percentage | bar) + " " +
  (if $limit > 0 then "\($tokens | count)/\($limit | count) (\($percentage)%)" else "\($percentage)%" end);
def git_fields:
  if $git == "" then ["no git" | paint(59)] else
    ($git | split("\n")) as [$branch, $upstream, $counts] |
    [ ("⎇ \($branch)" | clean | paint(155)),
      (if $upstream != "" then
        ($upstream | split("\t")) as [$ahead, $behind] | "↑\($ahead) ↓\($behind)" | paint(30)
      else empty end),
      ($counts | split("\t") as [$added, $removed] |
        ("+\($added)" | paint(70)) + " " + ("-\($removed)" | paint(160))) ]
  end;
def model: (.model.id // .model.display_name // "—") | clean | paint(30);

def duration:
  if . == null or . == "" then "—" else (tonumber / 60 | floor) as $minutes |
    if $minutes == 0 then "<1m"
    elif $minutes < 60 then "\($minutes)m"
    else "\($minutes / 60 | floor)hr" + (if $minutes % 60 == 0 then "" else " \($minutes % 60)m" end) end
  end;
# Tokens per second over API time, so idle waiting does not drag the rate down.
# One decimal always, matching the ccstatusline widget.
def speed($label; $tokens; $ms):
  if ($tokens | type) == "number" and $ms > 0
  then (($tokens * 10000 / $ms) | round) as $tenths
    | if $tenths >= 10000 then (($tenths / 1000) | round) as $thousands
        | "\($label): \($thousands / 10 | floor).\($thousands % 10)k t/s"
      else "\($label): \($tenths / 10 | floor).\($tenths % 10) t/s" end
  else "\($label): —" end;
.context_window as $ctx | $ctx.session_usage as $usage |
($ctx.context_tokens // 0) as $tokens | ($ctx.context_window_size // 0) as $limit |
(if $limit > 0 then [($tokens / $limit * 100 | round), 100] | min else 0 end) as $percentage |
($usage.cache_read_input_tokens + $usage.cache_creation_input_tokens) as $cached |
(.cost.total_api_duration_ms // 0) as $api_ms |
($usage.input_tokens) as $input_tokens |
($ctx.session_output_tokens) as $output_tokens |
(if ($input_tokens | type) == "number" and ($output_tokens | type) == "number"
 then $input_tokens + $output_tokens else null end) as $total_tokens |
row(git_fields + [model, ((.effort.level // "—") | clean | paint(155))]; ($cwd | clean); 30; $columns),
row([(speed("In"; $input_tokens; $api_ms) | paint(111)),
     (speed("Out"; $output_tokens; $api_ms) | paint(26)),
     (speed("Total"; $total_tokens; $api_ms) | paint(80))];
    "Session: \($elapsed | duration)"; 140; $columns),
row([("In: \($ctx.session_input_tokens | count)" | paint(111)),
     ("Out: \($ctx.session_output_tokens | count)" | paint(26)),
     ("Cached: \($cached | count)" | paint(70)),
     ("Cache Hit: \(if $cached == null then "—" elif $cached == 0 then "0%"
       else "\(($usage.cache_read_input_tokens / $cached * 1000 | round) / 10)%" end)" | paint(155))];
    context($percentage; $tokens; $limit); 26; $columns)
 ' <<< "$input")
printf '%s\n' "$output"

# Cache the footer with its timestamp and layout for the next call.
[ -d "$cache_dir" ] || mkdir -m 700 -p "$cache_dir"
printf '%s\t%s\t%s\t%s\t%s\n%s\n' \
  "$now" "$elapsed" "$attached" "$cwd" "$columns" "$output" > "$cache" 2>/dev/null || true
