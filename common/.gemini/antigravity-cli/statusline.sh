#!/bin/bash
# Antigravity CLI status line, using the ccstatusline 256-color palette.
# 1. Git branch, ahead/behind, line changes, model, agent state, cycle mode, cwd.
# 2. Session time, 5h reset countdown, weekly quota, remaining 5h quota bar.
# 3. Input/output/cached tokens, cache hit rate, context usage (orange when >200k).
# The last item of each row is right-aligned. Requires jq and timeout.
set -eo pipefail

git_snapshot() {
  GIT_OPTIONAL_LOCKS=0 timeout -k 0.05s 0.45s /bin/bash -c '
    cd -- "$1" || exit 1
    status=$(git status --porcelain=v2 --branch --untracked-files=no) || exit 1
    branch= oid= ab= dirty=0
    while IFS= read -r line; do
      case $line in
        "# branch.head "*) branch=${line#"# branch.head "} ;;
        "# branch.ab "*)   ab=${line#"# branch.ab "} ;;
        "# branch.oid "*)  oid=${line#"# branch.oid "} ;;
        "#"*) ;;
        *) dirty=1; break ;;
      esac
    done <<< "$status"
    [ "$branch" = "(detached)" ] && branch=${oid:0:7}
    upstream=
    [ -n "$ab" ] && { ahead=${ab%% *}; behind=${ab##* }; upstream="${ahead#+}"$'\''\t'\''"${behind#-}"; }
    added=0 removed=0
    if [ "$dirty" -ne 0 ]; then
      counts=$(git diff HEAD --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat -- 2>/dev/null) ||
        counts=$({ git diff --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat --;
                   git diff --no-ext-diff --no-textconv --ignore-submodules=dirty --no-relative --numstat --cached --; } 2>/dev/null)
      while IFS=$'\''\t'\'' read -r a r _; do
        case "$a:$r" in *[!:0-9]*|:*|*:) continue ;; esac
        added=$((added + a)); removed=$((removed + r))
      done <<< "$counts"
    fi
    printf "%s\n%s\n%s\t%s\n" "$branch" "$upstream" "$added" "$removed"
  ' statusline-git "$1" 2>/dev/null
}

cache_key() {
  key=${1//[^A-Za-z0-9._-]/_}
  [ "${#key}" -le 180 ] || key=${key:$((${#key} - 180))}
}

IFS= read -r -d '' input || true
[ -n "$input" ] || exit 0

{
  IFS= read -r -d '' cwd
  IFS= read -r -d '' session
} < <(jq -j '(.workspace.current_dir // .cwd // ""), "\u0000", (.conversation_id // .session_id // ""), "\u0000"' <<< "$input")

now=${EPOCHSECONDS:-}; [ -n "$now" ] || now=$(date +%s)
cache_base=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}
cache_dir="${cache_base%/}/agy-statusline-$UID"
[ -d "$cache_dir" ] || mkdir -m 700 -p "$cache_dir" 2>/dev/null || true

# Write session start time once (noclobber = atomic O_EXCL), read-only afterward.
elapsed=null
if [ -n "$session" ]; then
  cache_key "$session"; sf="$cache_dir/session-$key"
  [ -r "$sf" ] || ( set -o noclobber; printf '%s\n' "$now" > "$sf" ) 2>/dev/null || true
  IFS= read -r started < "$sf" 2>/dev/null || started=$now
  [[ $started =~ ^[0-9]+$ ]] || started=$now
  elapsed=$((now - started))
fi

# Cache only git_snapshot per cwd (10s TTL) so live session fields update immediately.
git=
if [ -n "$cwd" ]; then
  cache_key "$cwd"; gc="$cache_dir/git-$key"; stale= hit=0
  if [ -r "$gc" ]; then
    IFS= read -r -d '' cached < "$gc" || true
    hdr=${cached%%$'\n'*}; body=${cached#*$'\n'}; body=${body%$'\n'}
    updated=${hdr%%$'\t'*}; saved_cwd=${hdr#*$'\t'}
    if [ "$saved_cwd" = "$cwd" ] && [[ $updated =~ ^[0-9]+$ ]]; then
      stale=$body
      [ "$((now - updated))" -lt 10 ] && { git=$body; hit=1; }
    fi
  fi
  if [ "$hit" -eq 0 ]; then
    rc=0; git=$(git_snapshot "$cwd") || rc=$?
    if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
      git=$stale
    elif tmp=$(mktemp "$cache_dir/.git.XXXXXX" 2>/dev/null); then
      printf '%s\t%s\n%s\n' "$now" "$cwd" "$git" > "$tmp" 2>/dev/null && mv -f "$tmp" "$gc" 2>/dev/null || rm -f "$tmp"
    fi
  fi
fi

jq -r --arg cwd "$cwd" --arg git "$git" --argjson elapsed "$elapsed" --argjson now "$now" '
def paint($c): "\u001b[38;5;\($c)m" + . + "\u001b[39m";
def clean: gsub("[\u0000-\u001f\u007f-\u009f]"; " ");
def width:
  [scan("\\X") | if test("[\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}\\p{Bopomofo}\\p{Emoji_Presentation}　-〿！-｠￠-￦\ufe0f\u20e3]") then 2
    elif test("^[\\p{M}\\p{Cf}]+$") then 0 else 1 end] | add // 0;
def row($left; $right; $c; $cols):
  ($left | join(" | ") | gsub("\u001b\\[[0-9;]+m"; "") | width) as $used |
  ([$cols - $used - ($right | width), 1] | max) as $gap |
  ($left | join(" | " | paint(59))) + (" " * $gap) + ($right | paint($c));
def count:
  if . == null then "—"
  elif . >= 1e6 then ((. / 1e5 | round) / 10 | tostring) + "M"
  elif . >= 1e3 then ((. / 100 | round) / 10 | tostring) + "k"
  else tostring end;
def bar: (. * 16 / 100 | round) as $f | "[\("█" * $f)\("░" * (16 - $f))]";
def fmt_pct: if . == null then "—" else (. * 10 | round) as $t | "\($t / 10 | floor).\($t % 10)%" end;
def duration:
  if . == null then "—" else (. / 60 | floor) as $m |
    if $m == 0 then "<1m" elif $m < 60 then "\($m)m"
    else "\($m / 60 | floor)hr" + (if $m % 60 == 0 then "" else " \($m % 60)m" end) end
  end;
def span:
  if (. | type) != "number" or . <= 0 then "—" else (. / 60 | floor) as $m |
    if $m < 60 then "\($m) min" else "\($m / 60 | floor)h \($m % 60) min" end
  end;
def bucket($fam; $win):
  if type != "object" then null
  else .["\($fam)-\($win)"] // (to_entries | map(select((.key | test("(^|[-_])\($win)($|[-_])"; "i")) and (.value | type) == "object")) | .[0].value)
  end;
def pct:
  (if (.remaining_fraction | type) == "number" then .remaining_fraction * 100
   elif (.used_percentage | type) == "number" then 100 - .used_percentage
   else null end) | if . == null then null elif . < 0 then 0 elif . > 100 then 100 else . end;
def git_fields:
  if $git == "" then ["no git" | paint(59)] else
    ($git | split("\n")) as [$branch, $up, $counts] |
    [ ("⎇ \($branch)" | clean | paint(155)),
      (if $up != "" then ($up | split("\t")) as [$a, $b] | "↑\($a) ↓\($b)" | paint(30) else empty end),
      (($counts | split("\t")) as [$a, $r] | ("+\($a)" | paint(70)) + " " + ("-\($r)" | paint(160))) ]
  end;

(.terminal_width // 80) as $cols |
((.model.id // .model.display_name // "") | ascii_downcase | if test("claude|gpt|openai|anthropic") then "3p" else "gemini" end) as $fam |
(.quota | bucket($fam; "5h")) as $b5h |
(.quota | bucket($fam; "weekly")) as $bwk |
(($b5h.reset_in_seconds | numbers) //
 ($b5h.reset_time | (numbers | . - $now) // (strings | try (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601 - $now) catch empty)) //
 null) as $reset |
($b5h | pct) as $rem |
.context_window as $ctx | $ctx.current_usage as $u |
($ctx.context_window_size // 0) as $limit |
([$ctx.used_percentage // 0, 100] | min) as $raw_pct |
(($u.cache_read_input_tokens // 0) + ($u.cache_creation_input_tokens // 0)) as $cached |
(($u.input_tokens // 0) + $cached) as $turn_in |
(if $u != null then $turn_in else (($limit * $raw_pct / 100) | round) end) as $tokens |
(if $u != null and $limit > 0 then [$tokens / $limit * 100, 100] | min else $raw_pct end) as $ctx_pct |
(if $turn_in > 0 then (($u.cache_read_input_tokens // 0) / $turn_in * 1000 | round) / 10 else 0 end) as $hit |
row(git_fields + [((.model.display_name // .model.id // "—") | clean | paint(30)),
                  ((.agent_state // "—") | clean | paint(111)),
                  ((.cycle_mode // "default") | clean | paint(155))]; ($cwd | clean); 30; $cols),
row([("Session: \($elapsed | duration)" | paint(140)),
     ("Reset: \($reset | span)" | paint(30)),
     ("Weekly: \($bwk | pct | fmt_pct)" | paint(80))];
    if $rem == null then "[░░░░░░░░░░░░░░░░] —" else "\($rem | bar) \($rem | fmt_pct)" end; 80; $cols),
row([("In: \($ctx.total_input_tokens // 0 | count)" | paint(111)),
     ("Out: \($ctx.total_output_tokens // 0 | count)" | paint(26)),
     ("Cached: \($cached | count)" | paint(70)), ("Cache Hit: \($hit)%" | paint(155))];
    "\($ctx_pct | bar) " + (if $limit > 0 then "\($tokens | count)/\($limit | count) (\(($ctx_pct * 10 | round) / 10)%)" else "\(($ctx_pct * 10 | round) / 10)%" end);
    (if .exceeds_200k_tokens == true then 208 else 26 end); $cols)
' <<< "$input"
