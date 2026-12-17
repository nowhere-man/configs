#!/bin/bash
# Local Codex MCP status line. Requires jq and timeout.
# Shared fields use the ccstatusline ANSI 256 palette as RGB.
# 1. Git branch, ahead/behind, line changes, model, reasoning effort, cwd.
# 2. Session-wide In/Out/Total token speed (over active turn time), permissions, session elapsed time.
# 3. Session input/output/cached tokens, cache hit rate, context window usage.

URI=ui://statusline/current
STATE_KEY=com.openai/codex-statusline-state
SESSIONS_DIR="${CODEX_HOME:-$HOME/.codex}/sessions"
GIT_TTL=15
TICK_SECONDS=10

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

read -r -d '' PROGRAM <<'JQ' || true
def text($c; $v): {type: "text", props: {color: $c}, children: [$v | gsub("[ \t\r\n]+"; " ") | trim]};
def fields:
  if length > 0 then .[0], (.[1:][] | {type: "text", props: {color: "#5f5f5f"}, children: [" | "]}, .) else empty end;
def plain: if type == "string" then . else [.children[] | plain] | join("") end;
def width:
  [scan("\\X") | if test("[\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}\\p{Bopomofo}\\p{Emoji_Presentation}　-〿！-｠￠-￦\ufe0f\u20e3]") then 2
    elif test("^[\\p{M}\\p{Cf}]+$") then 0 else 1 end] | add // 0;
def aligned($cols):
  if $cols < 1 then fields else
    [.[:-1] | fields] as $left | .[-1] as $right |
    ([($left[], $right) | plain | width] | add // 0) as $used |
    # Codex collapses ASCII spaces in text leaves; always keep at least one NBSP gap.
    $left[], ("\u00a0" * ([$cols - $used, 1] | max)), $right
  end;
def count:
  if . == null then "—"
  elif . >= 1e6 then ((. / 1e5 | round) / 10 | tostring) + "M"
  elif . >= 1e3 then ((. / 100 | round) / 10 | tostring) + "k"
  else tostring end;
def duration:
  if . == 0 then "<1m" elif . < 60 then "\(.)m"
  else "\(. / 60 | floor)hr" + (if . % 60 == 0 then "" else " \(. % 60)m" end) end;
# Session-wide tokens/sec over cumulative active turn duration (ms), one decimal always.
def speed($label; $tokens; $ms):
  if ($tokens | type) == "number" and ($ms | type) == "number" and $ms > 0 then
    (($tokens * 10000 / $ms) | round) as $t |
    if $t >= 10000 then (($t / 1000) | round) as $k | "\($label): \($k / 10 | floor).\($k % 10)k t/s"
    else "\($label): \($t / 10 | floor).\($t % 10) t/s" end
  else "\($label): —" end;
def git_fields($git):
  if $git != "" then
    ($git | split("\n")) as [$branch, $up, $counts] |
    text("#afff5f"; "⎇ \($branch)"),
    (if $up != "" then ($up | split("\t")) as [$a, $b] | text("#008787"; "↑\($a) ↓\($b)") else empty end),
    (($counts | split("\t")) as [$a, $r] | {type: "text", children: [text("#5faf00"; "+\($a)"), " ", text("#d70000"; "-\($r)")]})
  else empty end;
def usage_fields($in_tot; $out_tot):
  .total as $t | .context as $ctx |
  (if $t != null then ($t.cache_read_input_tokens // 0) + ($t.cache_write_input_tokens // 0) else null end) as $cached |
  [ text("#87afff"; "In: \($in_tot | count)"),
    text("#005fd7"; "Out: \($out_tot | count)"),
    text("#5faf00"; "Cached: \($cached | count)"),
    text("#afff5f"; "Hit: \(if $in_tot == null then "—" elif $in_tot == 0 then "0%"
      else "\((($t.cache_read_input_tokens // 0) / $in_tot * 1000 | round) / 10)%" end)"),
    text("#005fd7";
      ($ctx.used_tokens // 0) as $tok | ($ctx.context_window_size // 0) as $lim |
      (if $lim > 0 then [$tok / $lim, 1] | min else 0 end) as $used |
      ($used * 16 | round) as $f |
      "[\("█" * $f)\("░" * (16 - $f))] " +
        (if $lim > 0 then "\($tok | count)/\($lim | count) (\($used * 100 | round)%)"
         elif $tok == 0 then "0%" else "\($tok | count)/—" end)) ];
def render($git; $elapsed; $active_ms; $cols):
  .thread as $th |
  if $th == null then null else
    $th.model as $m | $th.permissions as $p | $th.approval as $a | $th.usage.total as $t |
    ($t.total_input_tokens // $t.other_input_tokens // null) as $in_tot |
    ($t.output_tokens // null) as $out_tot |
    (if ($in_tot | type) == "number" and ($out_tot | type) == "number" then $in_tot + $out_tot else null end) as $tot |
    (if $p.display_name == "Full Access" then "Full Access"
     elif $a.policy == "on-request" and (($a.reviewer // "") | test("^auto[-_]review$")) then "Approve for me"
     else $p.display_name end) as $perm |
    {type: "text", children: [
      ([ git_fields($git),
         text("#008787"; $m.id // $m.display_name // "—"),
         (if $m.reasoning_level then text("#875f87"; $m.reasoning_level) else empty end),
         text("#008787"; $th.workspace.cwd // "") ] | aligned($cols)), "\n",
      ([ text("#87afff"; speed("In"; $in_tot; $active_ms)),
         text("#005fd7"; speed("Out"; $out_tot; $active_ms)),
         text("#5fd7d7"; speed("Total"; $tot; $active_ms)),
         (if $perm then text("status-mode"; $perm) else empty end),
         text("#af87d7"; "Session: \($elapsed / 60 | floor | duration)") ] | aligned($cols)), "\n",
      ($th.usage | usage_fields($in_tot; $out_tot) | aligned($cols))
    ]}
  end;
def ok($r): {jsonrpc: "2.0", id: .id, result: $r};
def err($c; $m): {jsonrpc: "2.0", id: .id, error: {code: $c, message: $m}};
def resource: {contents: [{uri: $uri, mimeType: "application/json", text: tojson}]};
def dispatch:
  if has("id") | not then empty
  elif .method == "initialize" then
    ok({protocolVersion: "2025-11-25", capabilities: {tools: {}, resources: {}},
        serverInfo: {name: "statusline", version: "1.0.0"}})
  elif .method == "ping" then ok({})
  elif .method == "tools/list" then
    ok({tools: [{name: "statusline", title: "statusline", inputSchema: {type: "object"},
        annotations: {readOnlyHint: true},
        _meta: {"openai/ui": {entrypoints: [{type: "statusline", resourceUri: $uri}]}}}]})
  elif .method == "resources/list" then
    ok({resources: [{uri: $uri, name: "statusline", mimeType: "application/json"}]})
  elif .method == "resources/templates/list" then ok({resourceTemplates: []})
  elif .method == "tools/call" and .params.name == "statusline" then
    ok({content: [{type: "text", text: "Select statusline in /statusline."}]})
  elif .method == "resources/read" then
    if .params.uri == $uri then ok(null | resource) else err(-32602; "unknown resource URI") end
  else err(-32601; "method not found") end;
JQ

# Resolve and incrementally scan the thread's rollout JSONL for active turn duration_ms.
update_active_ms() {
  local idx=$1 tid=$2 rf=${rollout[$1]}
  if [ -z "$rf" ] && [ -n "$tid" ] && [ "$seen" -ge "${rollout_next[$idx]:-0}" ] && [ -d "$SESSIONS_DIR" ]; then
    rollout_next[$idx]=$((seen + 5))
    local today f
    printf -v today '%(%Y/%m/%d)T' -1 2>/dev/null || today=$(date +%Y/%m/%d)
    for f in "$SESSIONS_DIR/$today"/rollout-*-"$tid".jsonl; do
      [ -r "$f" ] && { rf=$f; break; }
    done
    [ -n "$rf" ] || rf=$(find "$SESSIONS_DIR" -maxdepth 4 -name "rollout-*-$tid.jsonl" 2>/dev/null | head -n 1)
    rollout[$idx]=$rf
  fi
  [ -r "$rf" ] || return 0
  local fsize delta new_ms new_start
  fsize=$(wc -c < "$rf" 2>/dev/null); fsize=${fsize//[^0-9]/}
  [ -n "$fsize" ] && [ "$fsize" -gt "${rollout_off[$idx]:-0}" ] || return 0
  delta=$(tail -c +"$(( ${rollout_off[$idx]:-0} + 1 ))" "$rf" 2>/dev/null |
    grep -E '"type"[[:space:]]*:[[:space:]]*"(task_started|task_complete|turn_aborted)"' 2>/dev/null) || delta=
  if [ -z "$delta" ]; then
    rollout_off[$idx]=$fsize
    return 0
  fi
  if IFS=' ' read -r new_ms new_start < <(
    jq -sr --argjson ms "${active_ms[$idx]:-0}" --argjson start "${turn_start[$idx]:-0}" '
      reduce .[] as $e ({ms: $ms, start: $start};
        if $e.payload.type == "task_started" then .start = ($e.payload.started_at // .start)
        elif ($e.payload.type == "task_complete" or $e.payload.type == "turn_aborted") then
          .ms += ($e.payload.duration_ms // 0) | .start = 0
        else . end) | "\(.ms) \(.start)"
    ' <<< "$delta" 2>/dev/null
  ) && [[ $new_ms =~ ^[0-9]+$ ]] && [[ $new_start =~ ^[0-9]+$ ]]; then
    active_ms[$idx]=$new_ms turn_start[$idx]=$new_start rollout_off[$idx]=$fsize
  fi
}

# In-memory per-thread state, git cache, and last rendered response (zero cache files).
threads=() starts=() rollout=() rollout_off=() rollout_next=() active_ms=() turn_start=()
git_cwd= git_val= git_at=0
result= last_params= next_render=0 winch=0
trap 'winch=1' WINCH

while IFS= read -r request; do
  [ -n "$request" ] || continue
  if ! [[ $request =~ \"method\"[[:space:]]*:[[:space:]]*\"resources/read\" &&
          $request =~ \"uri\"[[:space:]]*:[[:space:]]*\"$URI\" ]]; then
    jq -c --arg uri "$URI" "$PROGRAM dispatch" <<< "$request" 2>/dev/null || true
    continue
  fi

  seen=$SECONDS
  prefix=${request%%\"params\"*}
  params=${request#*\"params\"}
  # Zero-fork fast path on idle polls (no stty/jq/git/file I/O).
  if [ -n "$result" ] && [ "$winch" -eq 0 ] && [ "$params" = "$last_params" ] &&
     [ "$seen" -lt "$next_render" ] &&
     [[ $prefix =~ \"id\"[[:space:]]*:[[:space:]]*([0-9]+|\"([^\"\\]|\\.)*\") ]]; then
    printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "${BASH_REMATCH[1]}" "$result"
    continue
  fi

  winch=0
  columns=0
  if size=$(trap '' TTOU; stty size 2>/dev/null </dev/tty); then
    # Codex starts its footer two columns in from the left edge.
    columns=$((${size##* } - 2))
  fi

  if ! { IFS= read -r -d '' id && IFS= read -r -d '' thread && IFS= read -r -d '' cwd; } < <(
    jq -j --arg uri "$URI" --arg state_key "$STATE_KEY" '
      select(has("id") and .method == "resources/read" and .params.uri == $uri) |
      (.params._meta[$state_key].thread // empty) as $t |
      (.id | tojson), "\u0000", ($t.id // ""), "\u0000", ($t.workspace.cwd // ""), "\u0000"
    ' <<< "$request" 2>/dev/null
  ); then
    jq -c --arg uri "$URI" "$PROGRAM dispatch" <<< "$request" 2>/dev/null || true
    continue
  fi

  i=0
  while [ "$i" -lt "${#threads[@]}" ] && [ "${threads[$i]}" != "$thread" ]; do i=$((i + 1)); done
  [ "$i" -lt "${#threads[@]}" ] || { threads[$i]=$thread; starts[$i]=$seen; active_ms[$i]=0; turn_start[$i]=0; rollout_off[$i]=0; }
  elapsed=$((seen - starts[i]))

  if [ "$params" != "$last_params" ] || [ "${turn_start[$i]:-0}" -gt 0 ] || [ -z "${rollout[$i]}" ]; then
    update_active_ms "$i" "$thread"
  fi
  cur_ms=${active_ms[$i]:-0}
  if [ "${turn_start[$i]:-0}" -gt 0 ]; then
    now=${EPOCHSECONDS:-}; [ -n "$now" ] || now=$(date +%s)
    in_flight=$((now - turn_start[i]))
    [ "$in_flight" -gt 0 ] && cur_ms=$((cur_ms + in_flight * 1000))
  elif [ -z "${rollout[$i]}" ] && [ "$cur_ms" -eq 0 ]; then
    # Fallback only when no rollout file exists for this thread.
    cur_ms=$((elapsed * 1000))
  fi

  if [ -z "$cwd" ]; then
    git=
  elif [ "$cwd" != "$git_cwd" ] || [ "$seen" -ge "$git_at" ]; then
    rc=0; new_git=$(git_snapshot "$cwd") || rc=$?
    if [ "$rc" -ne 124 ] && [ "$rc" -ne 137 ]; then
      git_val=$new_git git_cwd=$cwd git_at=$((seen + GIT_TTL))
    elif [ "$cwd" != "$git_cwd" ]; then
      git_val= git_cwd=$cwd git_at=$((seen + 5))
    fi
    git=$git_val
  else
    git=$git_val
  fi

  if rendered=$(jq -c --arg uri "$URI" --arg state_key "$STATE_KEY" --arg git "$git" \
      --argjson elapsed "$elapsed" --argjson active_ms "$cur_ms" --argjson columns "$columns" \
      "$PROGRAM"' .params._meta[$state_key] | render($git; $elapsed; $active_ms; $columns) | resource' \
      <<< "$request" 2>/dev/null) && [ -n "$rendered" ]; then
    result=$rendered last_params=$params next_render=$((seen + TICK_SECONDS))
    printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "$id" "$result"
  else
    printf '{"jsonrpc":"2.0","id":%s,"result":{"contents":[{"uri":"%s","mimeType":"application/json","text":"null"}]}}\n' "$id" "$URI"
  fi
done
