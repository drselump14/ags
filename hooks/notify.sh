#!/usr/bin/env bash
# Claude Code / Antigravity (agy) Stop & Notification hook -> macOS notification (click focuses kitty).
# Stop: shows a short summary of the final reply. Notification: shows the prompt message.
input=$(cat)
is_agy=$(jq -r 'has("hookEventName")' <<<"$input" 2>/dev/null || echo false)

if [[ $is_agy == true ]]; then
  proj=$(jq -r '(.cwd // .workspacePaths[0]? // "") | split("/")[-1]' <<<"$input")
  event=$(jq -r '.hookEventName // ""' <<<"$input")
  sid=$(jq -r '.conversationId // ""' <<<"$input")
  tp=$(jq -r '.transcriptPath // empty' <<<"$input")
else
  proj=$(jq -r '.cwd // "" | split("/")[-1]' <<<"$input")
  event=$(jq -r '.hook_event_name // ""' <<<"$input")
  sid=$(jq -r '.session_id // ""' <<<"$input")
  tp=$(jq -r '.transcript_path // empty' <<<"$input")
fi

# --- which session: name (/rename > auto title > last prompt), kitty tab, account profile
name=""
if [[ $is_agy != true && -f $tp ]]; then
  name=$(grep -E '"type":"custom-title"' "$tp" | tail -1 | jq -r '.customTitle // empty' 2>/dev/null)
  [[ -z $name ]] && name=$(grep -E '"type":"ai-title"' "$tp" | tail -1 | jq -r '.aiTitle // empty' 2>/dev/null)
fi
if [[ -z $name && -f $HOME/.claude/session-state/$sid.json ]]; then
  name=$(jq -r '.first_prompt // .prompt // empty' "$HOME/.claude/session-state/$sid.json")
fi
if [[ -z $name && $is_agy == true ]]; then
  name=$(jq -r '.lastUserInput // empty' <<<"$input")
fi
(( ${#name} > 60 )) && name="${name:0:57}..."
if [[ -z $name ]]; then
  [[ $is_agy == true ]] && name="Antigravity" || name="Claude Code"
fi

if [[ $is_agy == true ]]; then
  profile=agy
else
  case "$(basename "${CLAUDE_CONFIG_DIR:-$HOME/.claude}")" in
    .claude-work) profile=cwk ;; .claude-personal) profile=cpr ;; *) profile=main ;;
  esac
fi

tab=""
if [[ -n ${KITTY_WINDOW_ID:-} && -n ${KITTY_LISTEN_ON:-} ]]; then
  tab=$(kitty @ --to "$KITTY_LISTEN_ON" ls --match "id:$KITTY_WINDOW_ID" 2>/dev/null \
        | jq -r '[.[].tabs[] | select(.windows | length > 0) | .title] | first // empty' 2>/dev/null)
fi
subtitle="$proj"
[[ -n $tab && $tab != "$proj" && $tab != *"$proj" ]] && subtitle+=" · tab: $tab"
subtitle+=" · $profile"

if [[ $event == Notification ]]; then
  title="⏳ $name"
  msg=$(jq -r '.message // "Needs your input"' <<<"$input")
else
  title="✅ $name"
  if [[ $is_agy == true ]]; then
    err=$(jq -r '.error // empty' <<<"$input")
    if [[ -n $err ]]; then
      title="❌ $name"
      msg="$err"
    else
      msg=""
      [[ -f $tp ]] && msg=$(tail -n 80 "$tp" | jq -rs '
        [ .[] | select(.type=="PLANNER_RESPONSE")
              | (.response // .text // .content // empty)
              | select(type=="string" and length > 0) ] | last // empty' 2>/dev/null)
    fi
  else
    msg=$(jq -r '.last_assistant_message // empty' <<<"$input")
    if [[ -z $msg ]]; then
      [[ -f $tp ]] && msg=$(tail -n 200 "$tp" | jq -rs '
        [ .[] | select(.type=="assistant")
              | (.message.content // []) | map(select(.type=="text") | .text) | join("\n")
              | select(length > 0) ] | last // empty')
    fi
  fi
  # strip markdown, collapse whitespace, truncate
  msg=$(printf '%s' "$msg" | sed -E 's/```[a-z]*//g; s/[*_`#>|]//g; s/^[[:space:]]*[-•][[:space:]]+//' \
        | tr '\n' ' ' | tr -s '[:space:]' ' ' | sed -E 's/^ //')
  (( ${#msg} > 220 )) && msg="${msg:0:217}..."
  [[ -z $msg ]] && msg="Task done"
fi

# terminal-notifier treats a leading "-" or "[" specially; prefix guard
[[ $msg == [-\[]* ]] && msg=" $msg"
# On click: focus the exact kitty pane running this session, then raise kitty.
click=(-activate net.kovidgoyal.kitty)
if [[ -n ${KITTY_WINDOW_ID:-} && -n ${KITTY_LISTEN_ON:-} ]]; then
  kitty_bin=$(command -v kitty || echo /opt/homebrew/bin/kitty)
  click=(-execute "$kitty_bin @ --to '$KITTY_LISTEN_ON' focus-window --match id:$KITTY_WINDOW_ID; open -b net.kovidgoyal.kitty")
fi
if [[ $is_agy == true ]]; then
  (terminal-notifier -title "$title" -subtitle "$subtitle" -message "$msg" \
    -sound default -group "agy-$proj-${KITTY_WINDOW_ID:-0}" "${click[@]}" >/dev/null 2>&1 &)
  echo '{}'
else
  terminal-notifier -title "$title" -subtitle "$subtitle" -message "$msg" \
    -sound default -group "cc-$proj-${KITTY_WINDOW_ID:-0}" "${click[@]}" >/dev/null 2>&1
fi
exit 0
