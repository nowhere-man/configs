#!/bin/bash
# Antigravity CLI status line, using the ccstatusline 256-color palette.
# 1. Git branch, ahead/behind, staged and unstaged line changes, model display name,
#    agent state, cycle mode, working directory.
# 2. Session time, cost, quota reset countdown, with the remaining quota bar on the right.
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
# Hide the row rather than fail when a call arrives without a payload.
[ -n "$input" ] || exit 0
# Pull the three fields by pattern instead of starting jq on every call. The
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
  session=$(json_string "$input" conversation_id) || session=''
  columns=$(json_number "$input" terminal_width) || columns=80
  return 0
}
if ! read_fields; then
  {
    IFS= read -r -d '' cwd
    IFS= read -r -d '' session
    IFS= read -r -d '' columns
  } < <(jq -j '.workspace.current_dir, "\u0000", (.conversation_id // ""), "\u0000", (.terminal_width // 80), "\u0000"' <<< "$input")
fi
now=$(date +%s)
cache_dir="${TMPDIR:-/tmp}/agy-footer-$UID"
# The header carries the layout, so a resize or a directory change invalidates
# the footer without hashing anything.
session=${session//[^A-Za-z0-9._-]/_}
[ -n "$session" ] || session=default
cache="$cache_dir/session-$session"
started=$now
# Antigravity calls on state changes. Reuse the footer for up to 30 seconds.
if [ -r "$cache" ]; then
  IFS= read -r -d '' cached < "$cache" || true
  header=${cached%%$'\n'*}
  footer=${cached#*$'\n'}
  updated=${header%%$'\t'*}; rest=${header#*$'\t'}
  started=${rest%%$'\t'*}; rest=${rest#*$'\t'}
  saved_cwd=${rest%%$'\t'*}; saved_columns=${rest#*$'\t'}
  if [ "$saved_cwd" = "$cwd" ] && [ "$saved_columns" = "$columns" ] &&
     [[ $updated =~ ^[0-9]+$ ]] && [ "$((now - updated))" -lt 30 ]; then
    printf '%s' "$footer"
    exit 0
  fi
  [[ $started =~ ^[0-9]+$ ]] || started=$now
fi

elapsed=null
if [ -n "$session" ]; then
  elapsed=$((now - started))
fi
git=$(git_snapshot "$cwd") || git=''
output=$(jq -r --arg cwd "$cwd" --argjson columns "$columns" --arg git "$git" --argjson elapsed "$elapsed" --argjson now "$now" '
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
# Two decimals; an account without a price keeps the field unknown, not zero.
def money($usd):
  if ($usd | type) != "number" then "—"
  else ($usd * 100 | round) as $cents
    | "$\($cents / 100 | floor).\($cents % 100 | if . < 10 then "0\(.)" else "\(.)" end)"
  end;
# The quota countdown, shaped as "1h 20 min".
def span($seconds):
  if ($seconds | type) != "number" or $seconds <= 0 then "—"
  else ($seconds / 60 | floor) as $minutes
    | if $minutes < 60 then "\($minutes) min"
      else "\($minutes / 60 | floor)h \($minutes % 60) min" end
  end;
# The quota bar shows what is left, unlike the context bar on the last row.
def remaining_bar($percent):
  if ($percent | type) != "number" then "[░░░░░░░░░░░░░░░░] —"
  else (if $percent < 0 then 0 elif $percent > 100 then 100 else $percent end) as $left
    | (($left * 16 / 100) | round) as $filled
    | "[\("█" * $filled)\("░" * (16 - $filled))] \(($left * 10 | round) / 10)%"
  end;

(.cycle_mode // "") as $mode |
# The bucket for the active cycle. Accounts without quota data send no quota at all,
# which leaves cost and reset unknown rather than zero.
(.quota as $q |
  if ($q | type) == "array" then (($q | map(select(.cycle_mode == $mode)) | .[0]) // $q[0])
  elif ($q | type) == "object" then $q
  else null end) as $bucket |
(.cost.total_usd // .cost.total_cost_usd // .total_usd) as $cost_usd |
(if ($bucket.reset_in_seconds | type) == "number" then $bucket.reset_in_seconds
 elif ($bucket.reset_time | type) == "number" then $bucket.reset_time - $now
 else null end) as $reset_seconds |
(if ($bucket.remaining_fraction | type) == "number" then $bucket.remaining_fraction * 100
 elif ($bucket.used_percentage | type) == "number" then 100 - $bucket.used_percentage
 else null end) as $remaining |
.context_window as $ctx | $ctx.current_usage as $usage |
($ctx.context_window_size // 0) as $limit |
([$ctx.used_percentage // 0, 100] | min) as $percentage |
(($limit * $percentage / 100) | round) as $tokens |
(($usage.cache_read_input_tokens // 0) + ($usage.cache_creation_input_tokens // 0)) as $cached |
(if $cached > 0 then ($usage.cache_read_input_tokens / $cached * 1000 | round) / 10 else 0 end) as $hit |
row(git_fields + [((.model.display_name // .model.id // "—") | clean | paint(30)),
                  ((.agent_state // "—") | clean | paint(111)),
                  ((.cycle_mode // "default") | clean | paint(155))]; ($cwd | clean); 30; $columns),
row([("Session: \($elapsed | duration)" | paint(140)),
     ("Cost: \(money($cost_usd))" | paint(155)),
     ("Reset: \(span($reset_seconds))" | paint(30))];
    remaining_bar($remaining); 80; $columns),
row([("In: \($ctx.total_input_tokens // 0 | count)" | paint(111)),
     ("Out: \($ctx.total_output_tokens // 0 | count)" | paint(26)),
     ("Cached: \($cached | count)" | paint(70)), ("Cache Hit: \($hit)%" | paint(155))];
    context(($percentage * 10 | round / 10); $tokens; $limit); 26; $columns)
 ' <<< "$input")
printf '%s\n' "$output"

# Cache the footer with its timestamp and layout for the next call.
[ -d "$cache_dir" ] || mkdir -m 700 -p "$cache_dir"
printf '%s\t%s\t%s\t%s\n%s\n' "$now" "$started" "$cwd" "$columns" "$output" > "$cache" 2>/dev/null || true
