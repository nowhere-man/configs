#!/bin/bash
# Local STDIO MCP adapter. Runtime dependencies: Bash 3.2+, jq, optional Git.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SCRIPT="$SCRIPT_DIR/statusline.sh"

read -r -d '' JQ_PROGRAM <<'JQ' || true
def obj: if type == "object" then . else {} end;
def input_data:
  (.params | obj | ._meta | obj | .["com.openai/codex-statusline-state"]) as $s |
  select(($s | type) == "object" and ($s | length) > 0) |
  ($s.thread | obj) as $t | ($t.model | obj) as $m |
  ($t.usage | obj) as $u | ($u.total | obj) as $total |
  ($u.context | obj) as $ctx |
  {cwd: ($t.workspace | obj | .cwd), session_id: $t.id,
   provider: $m.provider, run_state: ($t.agent | obj | .state),
   approval_policy: ($t.approval | obj | .policy),
   permission: (if ($t.permissions | obj | .display_name) == "Full Access" then "Full Access"
     elif ($t.approval | obj | .policy) == "on-request"
          and ($t.approval | obj | .reviewer) == "auto-review"
     then "Approve for me" else null end),
   cost: {total_duration_ms: $elapsed_ms},
   model: {id: $m.id, display_name: $m.display_name},
   effort: {level: $m.reasoning_level}, version: ($s.app | obj | .cli_version),
   context_window: {
     context_tokens: $ctx.used_tokens, context_window_size: $ctx.context_window_size,
     session_input_tokens: $total.total_input_tokens,
     session_output_tokens: $total.output_tokens,
     session_usage: {cache_read_input_tokens: $total.cache_read_input_tokens,
                    cache_creation_input_tokens: $total.cache_write_input_tokens}}};
def hex($n):
  [($n / 16 | floor), ($n % 16)] |
  map(. as $i | "0123456789abcdef"[$i:$i+1]) | join("");
def color($n):
  if $n >= 16 and $n <= 231 then
    ($n - 16) as $i | [0,95,135,175,215,255] as $levels |
    [$levels[($i / 36 | floor)], $levels[($i / 6 | floor) % 6], $levels[$i % 6]]
  elif $n >= 232 and $n <= 255 then [(8 + ($n - 232) * 10)] | . + . + .
  else error("unsupported ANSI color") end |
  "#" + (map(hex(.)) | join(""));
def append_text($s):
  # Codex collapses ASCII padding; NBSP retains the script's right alignment.
  ($s | gsub("(?<padding> {2,})"; .padding | gsub(" "; "\u00a0")) |
    gsub("[\u0000-\u0008\u000b-\u001f\u007f]"; "")) as $text |
  if $text == "" then .
  elif .color == null then .children += [$text]
  else .children += [{type: "text", props: {color: .color}, children: [$text]}] end;
def ansi_tree:
  . as $output |
  ([match("\u001b\\[[0-9;]*m"; "g")] + [{offset: length, length: 0, string: ""}]) |
  reduce .[] as $m ({position: 0, color: null, children: []};
    append_text($output[.position:$m.offset]) |
    ($m.string | ltrimstr("\u001b[") | rtrimstr("m")) as $code |
    if $code == "" or $code == "0" or $code == "39" then .color = null
    elif ($code | test("^38;5;[0-9]{1,3}$")) then .color = color($code | split(";")[-1] | tonumber)
    else error("unsupported ANSI sequence") end |
    .position = ($m.offset + $m.length)) |
  if (.children | length) > 120 or ($output | utf8bytelength) > 12000 then
    error("statusline output too large")
  else {type: "text", children: .children} end;
def tool:
  {name: "statusline", title: "statusline",
   description: "Local three-line Bash status bar. Select through /statusline.",
   inputSchema: {type: "object", properties: {}, additionalProperties: false},
   annotations: {readOnlyHint: true, destructiveHint: false, openWorldHint: false},
   _meta: {"openai/ui": {entrypoints: [{type: "statusline", resourceUri: "ui://statusline/current"}]}}};
def success($result): {jsonrpc: "2.0", id: .id, result: $result};
def failure($code; $message): {jsonrpc: "2.0", id: .id, error: {code: $code, message: $message}};
def dispatch($output):
  if .method == "initialize" then
    .params.protocolVersion as $version |
    success({protocolVersion:
      (if (["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"] | index($version)) != null
       then $version else "2025-11-25" end),
      capabilities: {tools: {}, resources: {}}, serverInfo: {name: "statusline", version: "1.0.0"}})
  elif .method == "ping" then success({})
  elif .method == "tools/list" then success({tools: [tool]})
  elif .method == "resources/list" then
    success({resources: [{uri: "ui://statusline/current", name: "statusline", mimeType: "application/json"}]})
  elif .method == "resources/templates/list" then success({resourceTemplates: []})
  elif .method == "tools/call" then
    if .params.name != "statusline" then failure(-32602; "unknown tool") else
      success({content: [{type: "text", text: "Select statusline in /statusline; the UI is served as an MCP resource."}]}) end
  elif .method == "resources/read" then
    if .params.uri != "ui://statusline/current" then failure(-32602; "unknown resource URI") else
      success({contents: [{uri: "ui://statusline/current", mimeType: "application/json",
                          text: ($output | ansi_tree | tojson)}]}) end
  else failure(-32601; "method not found") end;
JQ

# Give the renderer its own process group and leave room for Codex's 1s deadline.
run_bounded() {
  local target watcher status monitor=false
  case "$-" in *m*) monitor=true ;; esac
  set -m
  "$@" <&0 &
  target=$!
  if [ "$monitor" = false ]; then set +m; fi
  (
    sleep 0.75 &
    local sleep_pid=$!
    trap 'kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM INT HUP
    wait "$sleep_pid" 2>/dev/null || exit 0
    kill -TERM -- "-$target" 2>/dev/null || true
    sleep 0.05
    kill -KILL -- "-$target" 2>/dev/null || true
  ) >/dev/null 2>&1 &
  watcher=$!
  if wait "$target" 2>/dev/null; then status=0; else status=$?; fi
  kill -KILL -- "-$target" 2>/dev/null || true
  kill -TERM "$watcher" 2>/dev/null || true
  wait "$watcher" 2>/dev/null || true
  return "$status"
}

terminal_width() {
  local size columns=80
  # shortcut: snapshots omit pane width; a sidebar can reduce the available space.
  if size=$(stty size 2>/dev/null </dev/tty) && [[ "$size" =~ ^[0-9]+[[:space:]]+([0-9]+)$ ]]; then
    columns="${BASH_REMATCH[1]}"
  fi
  if [ "$columns" -gt 4 ]; then columns=$((columns - 2)); else columns=4; fi
  printf '%s' "$columns"
}

main() {
  local request method input output session_id elapsed_ms=0 session_started now route
  # Session means elapsed time since this MCP process first observed the thread.
  local session_keys=() session_starts=() index

  while IFS= read -r request || [ -n "$request" ]; do
    if [ "${#request}" -gt 1048576 ]; then
      printf 'statusline: request exceeds 1 MiB\n' >&2
      return 1
    fi
    if ! route=$(jq -er '
      if type != "object" or .jsonrpc != "2.0" then error("invalid request")
      elif (has("id") | not) then "notification"
      elif (.method | type) != "string" then error("invalid method")
      elif .method == "resources/read" and .params.uri == "ui://statusline/current" then
        "statusline\t" + ((.params._meta["com.openai/codex-statusline-state"].thread.id // "") | tostring | gsub("[\u0000-\u001f]"; ""))
      else .method end' <<< "$request" 2>/dev/null); then
      printf '%s\n' '{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"invalid JSON-RPC request"}}'
      continue
    fi
    method="${route%%$'\t'*}"
    [ "$method" != notification ] || continue
    output=""
    if [ "$method" = statusline ]; then
      session_id="${route#*$'\t'}"
      elapsed_ms=0
      if [ -n "$session_id" ]; then
        now=$(date +%s)
        index=0
        while [ "$index" -lt "${#session_keys[@]}" ] && [ "${session_keys[$index]}" != "$session_id" ]; do
          index=$((index + 1))
        done
        if [ "$index" -eq "${#session_keys[@]}" ]; then
          session_keys[$index]="$session_id"; session_starts[$index]="$now"
        fi
        session_started="${session_starts[$index]}"
        if [ "$now" -ge "$session_started" ]; then elapsed_ms=$(((now - session_started) * 1000)); fi
      fi
      if input=$(jq -ce --argjson elapsed_ms "$elapsed_ms" "$JQ_PROGRAM input_data" <<< "$request" 2>/dev/null); then
        if ! output=$(GIT_OPTIONAL_LOCKS=0 run_bounded /bin/bash "$SCRIPT" --width "$(terminal_width)" <<< "$input" 2>/dev/null); then
          output='statusline: script failed or timed out (retrying)'
        fi
      else
        output='statusline: waiting for Codex thread state'
      fi
    fi
    jq -c --arg output "$output" "$JQ_PROGRAM dispatch(\$output)" <<< "$request"
  done
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main; fi
