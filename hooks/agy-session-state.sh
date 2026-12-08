#!/usr/bin/env bash
# Antigravity (agy) hook: keep one JSON state file per session in ~/.claude/session-state/
# for the `agent-top` TUI. Wired in ~/.gemini/config/hooks.json to:
# SessionStart, PreInvocation, PostToolUse, Stop.
# Always outputs `{}` on stdout and exits 0 so it can never block agy.

dir="$HOME/.claude/session-state"
mkdir -p "$dir"
input=$(cat)

sid=$(jq -r '.conversationId // empty' <<<"$input" 2>/dev/null)
event=$(jq -r '.hookEventName // empty' <<<"$input" 2>/dev/null)
if [[ -z $sid || -z $event ]]; then
  echo '{}'
  exit 0
fi
file="$dir/$sid.json"

# Walk up from PPID to find the running antigravity/agy process.
pid=$PPID
for _ in 1 2 3 4; do
  cmd=$(ps -o command= -p "$pid" 2>/dev/null || true)
  if printf '%s' "$cmd" | grep -qiE 'antigravity|agy'; then
    break
  fi
  parent=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
  [[ -z $parent || $parent == 0 || $parent == 1 ]] && break
  pid=$parent
done

prev='{}'
[[ -f $file ]] && prev=$(cat "$file" 2>/dev/null || echo '{}')

# On Stop, extract the last assistant text from transcript.jsonl if available.
stop_msg=""
if [[ $event == Stop ]]; then
  tp=$(jq -r '.transcriptPath // empty' <<<"$input" 2>/dev/null)
  if [[ -n $tp && -f $tp ]]; then
    stop_msg=$(tail -n 80 "$tp" | jq -rs '
      [ .[] | select(.type == "PLANNER_RESPONSE")
            | (.response // .text // .content // empty)
            | select(type == "string" and length > 0) ] | last // empty' 2>/dev/null || true)
  fi
fi

tmp=$(mktemp "$dir/.tmp.XXXXXX")
jq -n \
  --argjson in "$input" \
  --argjson prev "$prev" \
  --arg now "$(date +%s)" \
  --arg pid "${pid:-0}" \
  --arg kwin "${KITTY_WINDOW_ID:-}" \
  --arg klisten "${KITTY_LISTEN_ON:-}" \
  --arg tmux "${TMUX:-}" \
  --arg tpane "${TMUX_PANE:-}" \
  --arg stop_msg "$stop_msg" '
  def clip(n): tostring | gsub("[\\n\\t ]+"; " ") | if length > n then .[0:n-1] + "…" else . end;
  def activity:
    ($in.toolCall.name // "?") as $t
    | ($in.toolCall.args // {}) as $a
    | if   $t == "run_command" then "Bash: " + ($a.CommandLine // $a.toolSummary // "" | clip(400))
      elif ($t | test("^(read_file|view_file)$")) then "Read: " + ($a.Path // $a.AbsolutePath // "" | split("/") | last)
      elif ($t | test("^(edit_file|replace_file_content|multi_replace_file_content)$")) then "Edit: " + ($a.Path // $a.TargetFile // "" | split("/") | last)
      elif ($t | test("^(write_file|write_to_file)$")) then "Write: " + ($a.Path // $a.TargetFile // "" | split("/") | last)
      elif ($t | test("^(grep_search|find_by_name)$")) then "Search: " + ($a.Query // $a.Pattern // "" | clip(200))
      elif $t == "invoke_subagent" then "Agent: " + ($a.Role // $a.TypeName // $a.Prompt // "" | clip(300))
      elif $t == "search_web" then "Web: " + ($a.query // "" | clip(200))
      elif $t == "call_mcp_tool" then (($a.ServerName // "mcp") + ":" + ($a.ToolName // "?"))
      elif $t == "ask_question" then "Question: " + (($a.questions[0].question // "") | clip(200))
      else $t
      end;
  ($now | tonumber) as $ts
  | $in.hookEventName as $ev
  | ($in.cwd // ($in.workspacePaths[0]? // null) // $prev.cwd // "") as $cwd
  | ($in.lastUserInput // "" | clip(200)) as $prompt
  | ($prev + {
      agent: "agy",
      session_id: $in.conversationId,
      cwd: $cwd,
      transcript_path: ($in.transcriptPath // $prev.transcript_path // ""),
      model: ($in.modelName // $prev.model // ""),
      pid: ($pid | tonumber),
      kitty_window_id: $kwin,
      kitty_listen_on: $klisten,
      tmux: $tmux,
      tmux_pane: $tpane,
      config_dir: "",
      updated: $ts,
      started: ($prev.started // $ts)
    }) as $s
  | (if ($prev.first_prompt // "") == "" and ($prompt | length) > 0
     then $s + {first_prompt: ($prompt | clip(80))}
     else $s end) as $s
  | if $ev == "SessionStart" then
      $s + {state: "idle", activity: "session start"}
    elif $ev == "PreInvocation" then
      (if (($prev.state // "") != "working") or (($prompt | length) > 0 and $prompt != ($prev.prompt // "")) then
         $s + {state: "working",
               prompt: (if ($prompt | length) > 0 then $prompt else ($prev.prompt // "") end),
               activity: "thinking…",
               turn_start: $ts, turn_end: null, tools: 0, subagents: 0}
       else
         $s + {state: "working", activity: "thinking…"}
       end)
    elif $ev == "PostToolUse" then
      $s + {state: "working", activity: activity, tools: (($s.tools // 0) + 1)}
      + (if ($in.toolCall.name == "update_steps") and ($in.toolCall.args.steps | type == "array") then
           {todo_done: ([$in.toolCall.args.steps[] | select(.status == "done")] | length),
            todo_total: ($in.toolCall.args.steps | length),
            todo_current: ([$in.toolCall.args.steps[] | select(.status == "in_progress") | .title] | first // null)}
         else {} end)
    elif $ev == "Stop" then
      (($in.terminationReason // "") == "ERROR" or (($in.error // "") | length) > 0) as $err
      | if $err then
          $s + {state: "error", turn_end: $ts,
                activity: ($in.error // $in.terminationReason // "error" | clip(400))}
        else
          $s + {state: "done", turn_end: $ts,
                activity: (if ($stop_msg | length) > 0 then ($stop_msg | clip(600))
                           elif ($in.terminationReason // "") == "USER_CANCELED" then "canceled"
                           else "done" end)}
        end
    else $s end
' >"$tmp" 2>/dev/null && mv "$tmp" "$file" || rm -f "$tmp"

# Nudge the sketchybar agent-top widget (no-op when sketchybar isn't running).
sb=$(command -v sketchybar || echo /opt/homebrew/bin/sketchybar)
[[ -x $sb ]] && ("$sb" --trigger agent_sessions >/dev/null 2>&1 &)

echo '{}'
exit 0
