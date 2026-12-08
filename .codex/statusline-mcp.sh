#!/bin/bash
# Local Codex status line. Requires jq and macOS timeout.
# Shared fields use the ccstatusline ANSI 256 palette as RGB.
# Three rows with the last item of each row right-aligned.
# 1. Git branch, upstream ahead/behind commits, staged and unstaged line changes, model, reasoning effort, working directory.
# 2. permissions, approval policy, session elapsed time.
# 3. Input tokens, output tokens, cached tokens, cache hit rate, context window usage.

set -e

URI=ui://statusline/current
STATE_KEY=com.openai/codex-statusline-state
# Codex polls about once a second. Rebuild the footer at most every 10 seconds in the same view.
REFRESH_SECONDS=10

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
      elif $total.total_input_tokens == 0 then "0%"
      else "\(($total.cache_read_input_tokens / $total.total_input_tokens * 1000 | round) / 10)%" end)"),
    text("#005fd7";
      ($ctx.used_tokens // 0) as $tokens | ($ctx.context_window_size // 0) as $limit |
      (if $limit > 0 then [$tokens / $limit, 1] | min else 0 end) as $used |
      16 as $bar_width | ($used * $bar_width | round) as $filled |
      "[\("█" * $filled)\("░" * ($bar_width - $filled))] " +
        (if $limit > 0 then "\($tokens | count)/\($limit | count) (\($used * 100 | round)%)"
         elif $tokens == 0 then "0%" else "\($tokens | count)/—" end)) ];

def render($git; $minutes; $columns):
  .thread as $thread |
  $thread.model as $model | $thread.permissions as $permissions | $thread.approval as $approval |
  (if $permissions.display_name == "Full Access" then "Full Access"
   elif $approval.policy == "on-request" and $approval.reviewer == "auto-review" then "Approve for me"
   else $permissions.display_name end) as $permission |
  if $thread == null then null else
    {type: "text", children: [
      ([ git_fields($git),
         text("#008787"; $model.id // $model.display_name),
         (if $model.reasoning_level then text("#875f87"; $model.reasoning_level) else empty end),
         text("#008787"; $thread.workspace.cwd) ] | aligned($columns)), "\n",
      ([ (if $permission then text("status-mode"; $permission) else empty end),
         (if $approval.policy then text("status-metadata"; $approval.policy) else empty end),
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

# Elapsed time since this provider first saw each thread.
threads=() starts=()
last_thread='' last_cwd='' refresh_at=0
while IFS= read -r request; do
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

  seen=$SECONDS
  if [ "$seen" -ge "$refresh_at" ] || [ "$thread" != "$last_thread" ] ||
     [ "$cwd" != "$last_cwd" ]; then
    columns=0
    if size=$(stty size 2>/dev/null </dev/tty); then
      # Codex starts its footer two columns in from the left edge.
      columns=$((${size##* } - 2))
    fi
    i=0
    while [ "$i" -lt "${#threads[@]}" ] && [ "${threads[$i]}" != "$thread" ]; do
      i=$((i + 1))
    done
    if [ "$i" -eq "${#threads[@]}" ]; then
      threads[$i]=$thread starts[$i]=$seen
    fi
    minutes=$(((seen - starts[i]) / 60))
    git=$(git_snapshot "$cwd") || git=''
    result=$(jq -c --arg uri "$URI" --arg state_key "$STATE_KEY" --arg git "$git" \
      --argjson minutes "$minutes" --argjson columns "$columns" \
      "$PROGRAM"' .params._meta[$state_key] | render($git; $minutes; $columns) | resource' <<< "$request")
    last_thread=$thread last_cwd=$cwd
    refresh_at=$((seen + REFRESH_SECONDS))
  fi
  printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "$id" "$result"
done
