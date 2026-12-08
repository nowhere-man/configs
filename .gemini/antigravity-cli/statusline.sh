#!/bin/bash
# Antigravity CLI status line, using the ccstatusline 256-color palette.
# 1. Git branch, ahead/behind, staged and unstaged line changes, model ID, thinking effort, working directory.
# 2. Agent state, cycle mode, session elapsed time.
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
  IFS= read -r -d '' columns
} < <(jq -j '.workspace.current_dir, "\u0000", (.conversation_id // ""), "\u0000", (.terminal_width // 80), "\u0000"' <<< "$input")
now=$(date +%s)
layout=$(printf '%s\0' "$cwd" "$columns" | cksum)
layout=${layout%% *}
cache_dir="${TMPDIR:-/tmp}/agy-footer-$UID"
cache="$cache_dir/session-$session"
started=$now
# Antigravity calls on state changes. Reuse the footer for up to 10 seconds.
if [ -r "$cache" ]; then
  {
    read -r updated started saved_layout
    if [ "$layout" = "$saved_layout" ] && [ "$((now - updated))" -lt 10 ]; then
      cat
      exit 0
    fi
  } < "$cache"
fi

elapsed=null
if [ -n "$session" ]; then
  elapsed=$((now - started))
fi
git=$(git_snapshot "$cwd") || git=''
output=$(jq -r --arg cwd "$cwd" --argjson columns "$columns" --arg git "$git" --argjson elapsed "$elapsed" '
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
def duration:
  if . == null then "—" else (. / 60 | floor) as $minutes |
    if $minutes == 0 then "<1m"
    elif $minutes < 60 then "\($minutes)m"
    else "\($minutes / 60 | floor)hr" + (if $minutes % 60 == 0 then "" else " \($minutes % 60)m" end) end
  end;

.context_window as $ctx | $ctx.current_usage as $usage |
($ctx.context_window_size // 0) as $limit |
([$ctx.used_percentage // 0, 100] | min) as $percentage |
(($limit * $percentage / 100) | round) as $tokens |
(($usage.cache_read_input_tokens // 0) + ($usage.cache_creation_input_tokens // 0)) as $cached |
(if $cached > 0 then ($usage.cache_read_input_tokens / $cached * 1000 | round) / 10 else 0 end) as $hit |
row(git_fields + [((.model.id // "—") | clean | paint(30)),
                  ((.model.effort // "—") | clean | paint(155))]; ($cwd | clean); 30; $columns),
row([("\(.agent_state // "—")" | clean | paint(111)),
     ("\(.cycle_mode // "default")" | clean | paint(155))];
    "Session: \($elapsed | duration)"; 140; $columns),
row([("In: \($ctx.total_input_tokens // 0 | count)" | paint(111)),
     ("Out: \($ctx.total_output_tokens // 0 | count)" | paint(26)),
     ("Cached: \($cached | count)" | paint(70)), ("Cache Hit: \($hit)%" | paint(155))];
    context(($percentage * 10 | round / 10); $tokens; $limit); 26; $columns)
 ' <<< "$input")
printf '%s\n' "$output"

# Publish the complete output in one rename so concurrent callbacks can read it.
mkdir -m 700 -p "$cache_dir"
temporary=$(mktemp "$cache_dir/.footer.XXXXXX")
printf '%s %s %s\n%s\n' "$now" "$started" "$layout" "$output" > "$temporary"
mv -f "$temporary" "$cache"
