#!/bin/bash
# Local Codex status line. Requires jq and timeout.
# Shared fields use the ccstatusline ANSI 256 palette as RGB.
# Three rows with the last item of each row right-aligned.
# 1. Git branch, upstream ahead/behind commits, staged and unstaged line changes, model, reasoning effort, working directory.
# 2. Input, output and total token speed, permissions, session elapsed time.
# 3. Input tokens, output tokens, cached tokens, cache hit rate, context window usage.

set -e

URI=ui://statusline/current
STATE_KEY=com.openai/codex-statusline-state
# Refresh every 30 seconds; speed uses token deltas over the last 30 seconds.
REFRESH_SECONDS=30
SPEED_WINDOW_SECONDS=30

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

read -r -d '' PROGRAM <<'JQ' || true
def text($color; $value):
  {type: "text", props: {color: $color}, children: [$value | gsub("[ \t\r\n]+"; " ") | trim]};
def fields:
  if length > 0 then
    .[0], (.[1:][] | {type: "text", props: {color: "#5f5f5f"}, children: [" | "]}, .)
  else empty end;
def plain: if type == "string" then . else [.children[] | plain] | join("") end;
# shortcut: approximate common CJK and emoji widths until Codex exposes cell measurements.
def cells:
  if test("[\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}\\p{Bopomofo}\\p{Emoji_Presentation}　-〿！-｠￠-￦\ufe0f\u20e3]") then 2
  elif test("^[\\p{M}\\p{Cf}]+$") then 0 else 1 end;
def width: [scan("\\X") | cells] | add // 0;
def aligned($columns):
  if $columns < 1 then fields else
    [ .[:-1] | fields ] as $left | .[-1] as $right |
    ([($left[], $right) | plain | width] | add) as $used |
    # Codex collapses ASCII spaces in text leaves.
    $left[], ("\u00a0" * ($columns - $used) // ""), $right
  end;
def count:
  if . == null then "—"
  elif . >= 1e6 then ((. / 1e5 | round) / 10 | tostring) + "M"
  elif . >= 1e3 then ((. / 100 | round) / 10 | tostring) + "k"
  else tostring end;
def duration:
  if . == 0 then "<1m"
  elif . < 60 then "\(.)m"
  else "\(. / 60 | floor)hr" + (if . % 60 == 0 then "" else " \(. % 60)m" end) end;
# Tokens per second over the observed window, including idle time.
# One decimal always, and a k suffix from 1000 up, as the ccstatusline widget.
def speed($label; $tokens; $seconds):
  if ($tokens | type) == "number" and $seconds > 0
  then (($tokens * 10 / $seconds) | round) as $tenths
    | if $tenths >= 10000 then (($tenths / 1000) | round) as $thousands
        | "\($label): \($thousands / 10 | floor).\($thousands % 10)k t/s"
      else "\($label): \($tenths / 10 | floor).\($tenths % 10) t/s" end
  else "\($label): —" end;

def window_speed($samples; $now; $window):
  .thread.usage.total as $total |
  $total.other_input_tokens as $in | $total.output_tokens as $out |
  if ($in | type) != "number" or ($out | type) != "number" then
    {samples: $samples, input_tokens: null, output_tokens: null, seconds: 0}
  else
    {time: $now, input: $in, output: $out} as $current |
    (if ($samples | length) > 0 and
        ($in < $samples[-1].input or $out < $samples[-1].output)
     then [] else $samples end) as $history |
    ([$history[] | select(.time < $now)] + [$current]) as $history |
    # Keep one sample at/before the cutoff as the baseline for reported deltas.
    ([[$history[] | select(.time <= $now - $window)] | last] +
     [$history[] | select(.time > $now - $window)] | map(select(. != null))) as $history |
    $history[0] as $start |
    {samples: $history, input_tokens: ($in - $start.input),
     output_tokens: ($out - $start.output), seconds: ([$now - $start.time, $window] | min)}
  end;

def git_fields($git):
  if $git != "" then
    ($git | split("\n")) as [$branch, $upstream, $counts] |
    text("#afff5f"; "⎇ \($branch)"),
    (if $upstream != "" then
      ($upstream | split("\t")) as [$ahead, $behind] | text("#008787"; "↑\($ahead) ↓\($behind)")
    else empty end),
    ($counts | split("\t")) as [$added, $removed] |
    {type: "text", children: [text("#5faf00"; "+\($added)"), " ", text("#d70000"; "-\($removed)")]}
  else empty end;

def usage_fields:
  .total as $total | .context as $ctx |
  [ text("#87afff"; "In: \($total.total_input_tokens | count)"),
    text("#005fd7"; "Out: \($total.output_tokens | count)"),
    text("#5faf00"; "Cached: \(($total.cache_read_input_tokens + $total.cache_write_input_tokens) | count)"),
    text("#afff5f"; "Hit: \(if $total == null then "—"
      elif ($total.total_input_tokens // 0) == 0 then "0%"
      else "\(((($total.cache_read_input_tokens // 0) / $total.total_input_tokens) * 1000 | round) / 10)%" end)"),
    text("#005fd7";
      ($ctx.used_tokens // 0) as $tokens | ($ctx.context_window_size // 0) as $limit |
      (if $limit > 0 then [$tokens / $limit, 1] | min else 0 end) as $used |
      16 as $bar_width | ($used * $bar_width | round) as $filled |
      "[\("█" * $filled)\("░" * ($bar_width - $filled))] " +
        (if $limit > 0 then "\($tokens | count)/\($limit | count) (\($used * 100 | round)%)"
         elif $tokens == 0 then "0%" else "\($tokens | count)/—" end)) ];

def render($git; $minutes; $columns; $speed):
  .thread as $thread |
  $thread.model as $model | $thread.permissions as $permissions | $thread.approval as $approval |
  (if $permissions.display_name == "Full Access" then "Full Access"
   elif $approval.policy == "on-request" and $approval.reviewer == "auto-review" then "Approve for me"
   else $permissions.display_name end) as $permission |
  $speed.input_tokens as $in_tokens |
  $speed.output_tokens as $out_tokens |
  (if ($in_tokens | type) == "number" and ($out_tokens | type) == "number"
   then $in_tokens + $out_tokens else null end) as $total_tokens |
  if $thread == null then null else
    {type: "text", children: [
      ([ git_fields($git),
         text("#008787"; $model.id // $model.display_name),
         (if $model.reasoning_level then text("#875f87"; $model.reasoning_level) else empty end),
         text("#008787"; $thread.workspace.cwd) ] | aligned($columns)), "\n",
      ([ text("#87afff"; speed("In"; $in_tokens; $speed.seconds)),
         text("#005fd7"; speed("Out"; $out_tokens; $speed.seconds)),
         text("#5fd7d7"; speed("Total"; $total_tokens; $speed.seconds)),
         (if $permission then text("status-mode"; $permission) else empty end),
         text("#af87d7"; "Session: \($minutes | duration)") ] | aligned($columns)), "\n",
      ($thread.usage | usage_fields | aligned($columns))
    ]}
  end;

def success($result): {jsonrpc: "2.0", id: .id, result: $result};
def failure($code; $message): {jsonrpc: "2.0", id: .id, error: {code: $code, message: $message}};

def resource:
  {contents: [{uri: $uri, mimeType: "application/json", text: tojson}]};

def dispatch:
  if has("id") | not then empty
  elif .method == "initialize" then
    success({protocolVersion: "2025-11-25", capabilities: {tools: {}, resources: {}},
      serverInfo: {name: "statusline", version: "1.0.0"}})
  elif .method == "ping" then success({})
  elif .method == "tools/list" then
    success({tools: [{name: "statusline", title: "statusline", inputSchema: {type: "object"},
      annotations: {readOnlyHint: true},
      _meta: {"openai/ui": {entrypoints: [{type: "statusline", resourceUri: $uri}]}}}]})
  elif .method == "resources/list" then
    success({resources: [{uri: $uri, name: "statusline", mimeType: "application/json"}]})
  elif .method == "resources/templates/list" then success({resourceTemplates: []})
  elif .method == "tools/call" and .params.name == "statusline" then
    success({content: [{type: "text", text: "Select statusline in /statusline."}]})
  elif .method == "resources/read" then
    if .params.uri == $uri then success(null | resource)
    else failure(-32602; "unknown resource URI") end
  else failure(-32601; "method not found") end;
JQ

# Keep independent session clocks and rolling token samples for each thread.
threads=() starts=() samples=()
last_thread='' last_cwd='' refresh_at=0
# Extract one snapshot with pattern matches: the payload is machine-generated,
# so its keys are predictable and jq would only add a process on every poll.
parse_snapshot() {
  [[ $request =~ \"id\":([0-9]+) ]] || return 1
  id=${BASH_REMATCH[1]}
  [[ $request =~ \"thread\":\{\"id\":\"([^\"]*)\" ]] || return 1
  thread=${BASH_REMATCH[1]}
  [[ $request =~ \"cwd\":\"([^\"]*)\" ]] || return 1
  cwd=${BASH_REMATCH[1]}
  return 0
}
while IFS= read -r request; do
  # Everything that is not a read for our URI is protocol traffic.
  if ! [[ $request =~ \"method\"[[:space:]]*:[[:space:]]*\"resources/read\" &&
          $request =~ \"uri\"[[:space:]]*:[[:space:]]*\"$URI\" ]]; then
    jq -c --arg uri "$URI" "$PROGRAM dispatch" <<< "$request"
    continue
  fi
  if ! parse_snapshot; then
    if ! { IFS= read -r -d '' id && IFS= read -r -d '' cwd && IFS= read -r -d '' thread; } < <(
      jq -j --arg uri "$URI" --arg state_key "$STATE_KEY" '
        select(has("id") and .method == "resources/read" and .params.uri == $uri) |
        (.params._meta[$state_key].thread // empty) as $thread |
        (.id | tojson), "\u0000", $thread.workspace.cwd, "\u0000", $thread.id, "\u0000"
      ' <<< "$request"
    ); then
      jq -c --arg uri "$URI" "$PROGRAM dispatch" <<< "$request"
      continue
    fi
  fi

  seen=$SECONDS
  i=0
  while [ "$i" -lt "${#threads[@]}" ] && [ "${threads[$i]}" != "$thread" ]; do
    i=$((i + 1))
  done
  if [ "$i" -eq "${#threads[@]}" ]; then
    threads[$i]=$thread starts[$i]=$seen samples[$i]='[]'
  fi

  if [ "$seen" -ge "$refresh_at" ] || [ "$thread" != "$last_thread" ] ||
     [ "$cwd" != "$last_cwd" ]; then
    columns=0
    if size=$(trap '' TTOU; stty size 2>/dev/null </dev/tty); then
      # Codex starts its footer two columns in from the left edge.
      columns=$((${size##* } - 2))
    fi
    minutes=$(((seen - starts[i]) / 60))
    git=$(git_snapshot "$cwd") || git=''
    snapshot=$(jq -c --arg uri "$URI" --arg state_key "$STATE_KEY" --arg git "$git" \
      --argjson minutes "$minutes" --argjson columns "$columns" --argjson now "$seen" \
      --argjson window "$SPEED_WINDOW_SECONDS" --argjson samples "${samples[$i]}" \
      "$PROGRAM"' .params._meta[$state_key] | window_speed($samples; $now; $window) as $speed |
        $speed.samples, (render($git; $minutes; $columns; $speed) | resource)' <<< "$request")
    samples[$i]=${snapshot%%$'\n'*}
    result=${snapshot#*$'\n'}
    last_thread=$thread last_cwd=$cwd
    refresh_at=$((seen + REFRESH_SECONDS))
  fi
  printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "$id" "$result"
done
