#!/bin/sh
# Claude Touchbar hook: records what each Claude Code session is doing.
# Usage (from Claude Code hooks): claudebar-hook.sh idle|working|waiting|done|end
# Writes ~/.claude/claudebar/sessions/<session_id> as: state since workStart updated tool
# Must stay silent on stdout (UserPromptSubmit output would be added to the prompt), except to hold back
# a spoken "change model to ..." below.

state="$1"
dir="$HOME/.claude/claudebar/sessions"
mkdir -p "$dir" 2>/dev/null

input=$(cat)
field() { printf '%s' "$input" | plutil -extract "$1" raw -o - - 2>/dev/null || true; }
sid=$(field session_id)
case "$sid" in *"Could not extract"*) sid="" ;; esac
tool=$(field tool_name)
case "$tool" in *"Could not extract"*) tool="" ;; esac
tool=$(printf '%s' "$tool" | tr -cd 'A-Za-z0-9_.-')
[ -z "$sid" ] && sid=default
sid=$(printf '%s' "$sid" | tr -cd 'A-Za-z0-9_-')
f="$dir/$sid"

# Milestones for the "done" celebration: a successful git push / git commit / test run.
# PostToolUse only fires when the tool succeeded (failures go to PostToolUseFailure).
if [ "$tool" = "Bash" ] && [ "$(field hook_event_name)" = "PostToolUse" ]; then
  cmd=$(field tool_input.command)
  kind=""
  case "$cmd" in
    *"git push"*) kind=push ;;
    *"git commit"*) kind=commit ;;
    *"npm test"*|*"npm run test"*|*"pnpm test"*|*"pnpm run test"*|*"yarn test"*|*"bun test"*|*pytest*|*"go test"*|*"cargo test"*|*"swift test"*|*vitest*|*jest*|*"xcodebuild test"*|*rspec*|*phpunit*|*"mix test"*|*"dotnet test"*) kind=tests ;;
  esac
  if [ -n "$kind" ]; then
    mkdir -p "$HOME/.claude/claudebar/events" 2>/dev/null
    printf '%s %s\n' "$kind" "$(date +%s)" >> "$HOME/.claude/claudebar/events/$sid"
  fi
fi

# Remember where this session's transcript lives (the app reads model + token usage from it).
meta="$HOME/.claude/claudebar/meta"
transcript=$(field transcript_path); case "$transcript" in *"Could not extract"*) transcript="" ;; esac
cwd=$(field cwd); case "$cwd" in *"Could not extract"*) cwd="" ;; esac
if [ -n "$transcript" ] && [ "$state" != "end" ]; then
  mkdir -p "$meta" 2>/dev/null
  # Lines 3-4: the app hosting this session (so tapping the bar can bring it forward).
  # Worked out once per session: bundle id the app passed down, and our ancestor pids.
  app=""; chain=""
  if [ -f "$meta/$sid" ]; then
    app=$(sed -n 3p "$meta/$sid"); chain=$(sed -n 4p "$meta/$sid")
  fi
  if [ -z "$chain" ]; then
    app=$(printf '%s' "${__CFBundleIdentifier:-}" | tr -cd 'A-Za-z0-9._-')
    p=$PPID; i=0
    while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null && [ $i -lt 15 ]; do
      chain="$chain $p"
      p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
      i=$((i + 1))
    done
    chain=${chain# }
  fi
  # Lines 5-6: project and git branch. Read here because this runs inside Terminal or Claude, which
  # already have access to the folder; the app reading it could bring up a macOS permission prompt.
  project=${cwd##*/}; branch=""
  if [ -n "$cwd" ]; then
    { read -r top; read -r common; read -r ref; } <<GIT
$(unset GIT_DIR GIT_WORK_TREE; git -C "$cwd" rev-parse --show-toplevel --git-common-dir --symbolic-full-name HEAD 2>/dev/null)
GIT
    case "$top" in /*) project=${top##*/} ;; esac
    case "$common" in /*/.git) common=${common%/.git}; project=${common##*/} ;; esac   # worktree: name the main repository
    case "$ref" in refs/heads/*) branch=${ref#refs/heads/} ;; esac                     # otherwise not on a branch
  fi
  # Line 7: the project's own slash commands and skills (names only), for the Touch Bar command list.
  # Listed here for the same reason: the app reading the project folder could bring up a permission prompt.
  pcmds=""
  for root in "$cwd" "$top"; do
    [ -n "$root" ] || continue
    for cf in "$root"/.claude/commands/*.md; do [ -f "$cf" ] && { n=${cf##*/}; pcmds="$pcmds ${n%.md}"; }; done
    for cf in "$root"/.claude/skills/*/SKILL.md; do [ -f "$cf" ] && { n=${cf%/SKILL.md}; pcmds="$pcmds ${n##*/}"; }; done
    [ "$top" = "$cwd" ] && break
  done
  # Line 8: how Claude Code was started (cli, claude-vscode, claude-desktop...), so the Touch Bar can
  # leave out terminal-only commands where there's no terminal (the VS Code panel, the Claude app).
  entry=$(printf '%s' "${CLAUDE_CODE_ENTRYPOINT:-}" | tr -cd 'A-Za-z0-9._-')
  printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n' "$transcript" "$cwd" "$app" "$chain" "$project" "$branch" "${pcmds# }" "$entry" > "$meta/$sid"
fi

if [ "$state" = "end" ]; then
  rm -f "$f" "$HOME/.claude/claudebar/meta/$sid" "$HOME/.claude/claudebar/events/$sid"
  exit 0
fi

# "Change model to Opus", "set effort to high": Claude can't do these itself, so hold the prompt back and leave
# the slash command for the app to type. Only for a short prompt that asks for nothing else, in a terminal, and
# only while the app is running and allowed to type. No tool name means this is UserPromptSubmit.
root="$HOME/.claude/claudebar"
if [ "$state" = "working" ] && [ -z "$tool" ] && [ "${CLAUDE_CODE_ENTRYPOINT:-}" = "cli" ] \
   && kill -0 "$(cat "$root/can-type" 2>/dev/null)" 2>/dev/null; then
  prompt=$(field prompt)
  slash=""; ask=""
  # Never a slash command, typed by you or by the app: holding back what the app just typed would loop forever.
  case "$prompt" in [[:space:]]*|/*) own=1 ;; *) own="" ;; esac
  if [ -z "$own" ] && [ "${#prompt}" -le 80 ] && [ "$(printf '%s' "$prompt" | wc -l)" -eq 0 ]; then
    ask=$(printf '%s' "$prompt" | tr 'A-Z' 'a-z' | sed -E 's/,//g; s/[.!? ]+$//; s/^ +//; s/^((please|can you|could you|hey|okay|ok|claude|now) )+//; s/( please| now)+$//')
    to=$(printf '%s' "$ask" | sed -nE 's/^(change|switch|set)( the| my| your)?( ai| claude)?( model)?( over| back)? to (claude )?(.*)$/\7/p' \
      | sed -E 's/ model$//; s/ point /./; s/one/1/g; s/two/2/g; s/three/3/g; s/four/4/g; s/five/5/g; s/six/6/g; s/seven/7/g; s/eight/8/g; s/nine/9/g')
    if printf '%s' "$to" | grep -qE '^(opus|sonnet|haiku|fable)$'; then
      slash="/model $to"
    elif printf '%s' "$to" | grep -qE '^(opus|sonnet|haiku|fable) [0-9](\.[0-9])?$'; then
      slash="/model claude-$(printf '%s' "$to" | tr ' .' '--')"
    else
      to=$(printf '%s' "$ask" | sed -nE 's/^(change|switch|set)( the| my| your)?( thinking| model)? effort( level)? to (.*)$/\5/p')
      case "$to" in
        low|medium|high|max) slash="/effort $to" ;;
        "extra high"|"x high"|x-high|xhigh) slash="/effort xhigh" ;;
        maximum) slash="/effort max" ;;
      esac
      if [ -z "$slash" ]; then
        case $(printf '%s' "$ask" | sed -E 's/^(show|open|check|see|view|run|do)( me)?( the| my)? //') in
          usage|"plan usage"|"usage limits"|limits) slash="/usage" ;;
          init|"init command"|initialize|"the init") slash="/init" ;;
        esac
      fi
    fi
  fi
  # "Open a new claude session in my-project"
  if [ -z "$slash" ] && [ -n "$ask" ]; then
    case "$ask" in
      open*|start*|launch*|create*|make*)
        folder=$(/usr/bin/python3 -I "$HOME/.claude/claudebar/claudebar-folder.py" "$ask" "$cwd" 2>/dev/null)
        case "$folder" in /*) slash="open $folder" ;; esac ;;
    esac
  fi
  if [ -n "$slash" ]; then
    mkdir -p "$root/typed" && printf '%s\n' "$slash" > "$root/typed/$sid"
    said=$(printf '%s' "$slash" | sed 's/[\\"]/\\&/g')
    printf '{"decision":"block","reason":"Claude Touchbar: %s","hookSpecificOutput":{"hookEventName":"UserPromptSubmit","suppressOriginalPrompt":true}}\n' "$said"
    exit 0
  fi
fi

now=$(date +%s)
pstate=""; psince=$now; pwork=$now
if [ -f "$f" ]; then
  read -r pstate psince pwork _rest < "$f"
fi

since=$now; work=$now
case "$state" in
  working)
    if [ "$pstate" = "working" ] || [ "$pstate" = "waiting" ]; then work=$pwork; fi
    [ "$pstate" = "working" ] && since=$psince
    ;;
  waiting|done)
    if [ "$pstate" = "working" ] || [ "$pstate" = "waiting" ]; then work=$pwork; fi
    [ "$pstate" = "$state" ] && since=$psince
    ;;
esac

printf '%s %s %s %s %s\n' "$state" "$since" "$work" "$now" "$tool" > "$f.tmp" && mv -f "$f.tmp" "$f"
exit 0
