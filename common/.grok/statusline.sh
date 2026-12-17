#!/bin/bash
# Grok Build status line, using the ccstatusline 256-color palette.
# 1. Git branch, ahead/behind, line changes, model, reasoning effort, cwd.
# 2. Session-wide In/Out/Total token speed (over cumulative API duration), session elapsed time.
# 3. Session input/output/cached tokens, cache hit rate, live context usage.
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

columns=${COLUMNS:-80}
[[ $columns =~ ^[0-9]+$ ]] && [ "$columns" -gt 0 ] || columns=80

IFS= read -r -d '' input || true
[ -n "$input" ] || exit 0

{
  IFS= read -r -d '' cwd
  IFS= read -r -d '' session
  IFS= read -r -d '' dur_ms
} < <(jq -j '(.workspace.current_dir // .cwd // ""), "\u0000", (.session_id // ""), "\u0000", ((.cost.total_duration_ms | numbers | floor) // ""), "\u0000"' <<< "$input")

now=${EPOCHSECONDS:-}; [ -n "$now" ] || now=$(date +%s)
cache_base=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}
cache_dir="${cache_base%/}/grok-statusline-$UID"
[ -d "$cache_dir" ] || mkdir -m 700 -p "$cache_dir" 2>/dev/null || true

# Record session start timestamp once (write-once via noclobber, read-only afterward).
elapsed=null
if [ -n "$session" ]; then
  cache_key "$session"; sf="$cache_dir/session-$key"
  init=$now
  [[ $dur_ms =~ ^[0-9]+$ ]] && init=$((now - dur_ms / 1000))
  [ -r "$sf" ] || ( set -o noclobber; printf '%s\n' "$init" > "$sf" ) 2>/dev/null || true
  IFS= read -r started < "$sf" 2>/dev/null || started=$init
  [[ $started =~ ^[0-9]+$ ]] || started=$init
  elapsed=$((now - started))
  [ "$elapsed" -ge 0 ] || elapsed=0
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

jq -r --arg cwd "$cwd" --arg git "$git" --argjson columns "$columns" --argjson elapsed "$elapsed" '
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
def duration:
  if . == null then "—" else (. / 60 | floor) as $m |
    if $m == 0 then "<1m" elif $m < 60 then "\($m)m"
    else "\($m / 60 | floor)hr" + (if $m % 60 == 0 then "" else " \($m % 60)m" end) end
  end;
# Session-wide tokens/sec over cumulative API duration, one decimal always.
def speed($label; $tokens; $ms):
  if ($tokens | type) == "number" and ($ms | type) == "number" and $ms > 0 then
    (($tokens * 10000 / $ms) | round) as $t |
    if $t >= 10000 then (($t / 1000) | round) as $k | "\($label): \($k / 10 | floor).\($k % 10)k t/s"
    else "\($label): \($t / 10 | floor).\($t % 10) t/s" end
  else "\($label): —" end;
def git_fields:
  if $git == "" then ["no git" | paint(59)] else
    ($git | split("\n")) as [$branch, $up, $counts] |
    [ ("⎇ \($branch)" | clean | paint(155)),
      (if $up != "" then ($up | split("\t")) as [$a, $b] | "↑\($a) ↓\($b)" | paint(30) else empty end),
      (($counts | split("\t")) as [$a, $r] | ("+\($a)" | paint(70)) + " " + ("-\($r)" | paint(160))) ]
  end;

(.terminal_width // $columns) as $cols |
.context_window as $ctx | $ctx.session_usage as $u |
($ctx.context_tokens // 0) as $ctx_tokens | ($ctx.context_window_size // 0) as $limit |
([($ctx.used_percentage // (if $limit > 0 then ($ctx_tokens / $limit * 100 | round) else 0 end)), 100] | min) as $pct |
($u.cache_read_input_tokens // 0) as $cache_read |
(if $u != null then $cache_read + ($u.cache_creation_input_tokens // 0) else null end) as $cached |
($ctx.session_input_tokens // (if $u != null then ($u.input_tokens // 0) + $cached else null end)) as $in_tot |
($ctx.session_output_tokens // $u.output_tokens // null) as $out_tot |
(if ($in_tot | type) == "number" and ($out_tot | type) == "number" then $in_tot + $out_tot else null end) as $tot |
(.cost.total_api_duration_ms // 0) as $api_ms |
row(git_fields + [((.model.id // .model.display_name // "—") | clean | paint(30)),
                  ((.effort.level // "—") | clean | paint(155))]; ($cwd | clean); 30; $cols),
row([(speed("In"; $in_tot; $api_ms) | paint(111)),
     (speed("Out"; $out_tot; $api_ms) | paint(26)),
     (speed("Total"; $tot; $api_ms) | paint(80))];
    "Session: \($elapsed | duration)"; 140; $cols),
row([("In: \($in_tot | count)" | paint(111)),
     ("Out: \($out_tot | count)" | paint(26)),
     ("Cached: \($cached | count)" | paint(70)),
     ("Cache Hit: \(if $in_tot == null then "—" elif $in_tot == 0 then "0%" else "\(($cache_read / $in_tot * 1000 | round) / 10)%" end)" | paint(155))];
    "\($pct | bar) " + (if $limit > 0 then "\($ctx_tokens | count)/\($limit | count) (\($pct)%)" else "\($pct)%" end); 26; $cols)
' <<< "$input"
