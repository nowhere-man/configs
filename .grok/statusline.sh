#!/bin/bash
# Grok Build status line, using the ccstatusline 256-color palette.
# 1. Git branch, ahead/behind, staged and unstaged line changes, model, reasoning effort, working directory.
# 2. Current turn elapsed time, cumulative API wait, session elapsed time.
# 3. Input tokens, output tokens, cached tokens, cache hit rate, context usage.
# The last item of each row is right-aligned. Requires jq and macOS timeout.
set -eo pipefail

git_snapshot() {
  GIT_OPTIONAL_LOCKS=0 timeout -k 0.05s 0.45s /bin/bash -o pipefail -c '
    cd -- "$1" || exit 1
    branch=$(git symbolic-ref --quiet --short HEAD || git rev-parse --short HEAD) || exit 1
    upstream=$(git rev-list --left-right --count "HEAD...@{upstream}" 2>/dev/null) || upstream=
    printf "%s\n%s\n" "$branch" "$upstream"
    {
      git diff --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat -- &&
      git diff --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat --cached --
    } |
      awk '\''$1 != "-" { added += $1; removed += $2 }
        END { printf "%.0f\t%.0f\n", added, removed }'\''
  ' statusline-git "$1" 2>/dev/null
}

IFS= read -r -d '' input || true
{
  IFS= read -r -d '' cwd
  IFS= read -r -d '' session
  IFS= read -r -d '' trigger
  IFS= read -r -d '' elapsed
} < <(jq -j '.workspace.current_dir, "\u0000", .session_id, "\u0000", .trigger, "\u0000", (.cost.total_duration_ms // ""), "\u0000"' <<< "$input")
columns=${COLUMNS:-80}
now=$(date +%s)
key=$(printf '%s\0' "$session" "$cwd" "$columns" | cksum)
cache_dir="${TMPDIR:-/tmp}/grok-footer-$UID"
cache="$cache_dir/${key%% *}"
# Grok also calls on state changes. Reuse the footer between 10-second refreshes.
attached=''
if [ -r "$cache" ]; then
  {
    IFS=$'\t' read -r updated saved_elapsed saved_attached
    if [ "$trigger" != refresh_interval ] && [ "$((now - updated))" -lt 10 ]; then
      cat
      exit 0
    fi
  } < "$cache"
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
.context_window as $ctx | $ctx.session_usage as $usage |
($ctx.context_tokens // 0) as $tokens | ($ctx.context_window_size // 0) as $limit |
(if $limit > 0 then [($tokens / $limit * 100 | round), 100] | min else 0 end) as $percentage |
($usage.cache_read_input_tokens + $usage.cache_creation_input_tokens) as $cached |
(.turn.started_at_ms | if . == null then null else [($now - . / 1000), 0] | max end) as $turn_seconds |
row(git_fields + [model, ((.effort.level // "—") | clean | paint(155))]; ($cwd | clean); 30; $columns),
row([("Turn: \($turn_seconds | duration)" | paint(111)),
     ("API: \(.cost.total_api_duration_ms | if . == null then null else . / 1000 end | duration)" | paint(26))];
    "Session: \($elapsed | duration)"; 140; $columns),
row([("In: \($ctx.session_input_tokens | count)" | paint(111)),
     ("Out: \($ctx.session_output_tokens | count)" | paint(26)),
     ("Cached: \($cached | count)" | paint(70)),
     ("Cache Hit: \(if $cached == null then "—" elif $cached == 0 then "0%"
       else "\(($usage.cache_read_input_tokens / $cached * 1000 | round) / 10)%" end)" | paint(155))];
    context($percentage; $tokens; $limit); 26; $columns)
 ' <<< "$input")
printf '%s\n' "$output"

# Publish the complete output in one rename so concurrent callbacks can read it.
mkdir -m 700 -p "$cache_dir"
temporary=$(mktemp "$cache_dir/.footer.XXXXXX")
printf '%s\t%s\t%s\n%s\n' "$now" "$elapsed" "$attached" "$output" > "$temporary"
mv -f "$temporary" "$cache"
