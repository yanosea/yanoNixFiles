#
# zellij configuration and auto-attach
#

_zellij_is_exited() {
  [[ $1 == *"(EXITED - attach to resurrect)"* ]]
}

# print the newest live session, or the newest exited one
_zellij_pick_session() {
  local want=$1 line name
  local -a names
  while IFS= read -r line; do
    [[ -n ${line//[[:space:]]/} ]] || continue
    if _zellij_is_exited "$line"; then
      [[ $want == exited ]] || continue
    else
      [[ $want == live ]] || continue
    fi
    name=${line%% *}
    [[ -n $name ]] && names+=("$name")
  done < <(command zellij list-sessions --no-formatting 2>/dev/null)
  (( $#names )) || return 1
  print -r -- "${names[-1]}"
}

_zellij_session_live() {
  local target=$1 line
  while IFS= read -r line; do
    [[ -n ${line//[[:space:]]/} ]] || continue
    if [[ ${line%% *} == "$target" ]]; then
      _zellij_is_exited "$line" && return 1
      return 0
    fi
  done < <(command zellij list-sessions --no-formatting 2>/dev/null)
  return 1
}

_zellij_version_mismatch() {
  local client pid exe version
  client=$(command zellij --version 2>/dev/null | awk '{print $2}')
  [[ -n $client ]] || return 1
  local -a pids
  pids=(${(f)"$(pgrep -f 'zellij.*--server .*contract_version_1/' 2>/dev/null)"})
  (( $#pids )) || return 1
  local re='zellij[^/]*([0-9]+\.[0-9]+\.[0-9]+)'
  for pid in $pids; do
    exe=
    if [[ -r /proc/$pid/exe ]]; then
      exe=$(readlink -f "/proc/$pid/exe" 2>/dev/null)
    elif command -v lsof >/dev/null 2>&1; then
      exe=$(lsof -p "$pid" -a -d txt -Fn 2>/dev/null | sed -n 's/^n//p' | head -n 1)
    fi
    exe=${exe% (deleted)}
    [[ -n $exe ]] || continue
    version=
    if [[ -x $exe ]]; then
      version=$("$exe" --version 2>/dev/null | awk '{print $2}')
    fi
    if [[ -z $version && $exe =~ $re ]]; then
      version=$match[1]
    fi
    if [[ -n $version && $version != $client ]]; then
      REPLY="running server $version differs from client $client"
      return 0
    fi
  done
  return 1
}

zellij-upgrade() {
  local assume_yes=0 session=
  while (( $# )); do
    case $1 in
      -y|--yes) assume_yes=1 ;;
      -*) print -u2 -- "usage: zellij-upgrade [-y|--yes] [session]"; return 2 ;;
      *)
        if [[ -n $session ]]; then
          print -u2 -- "usage: zellij-upgrade [-y|--yes] [session]"
          return 2
        fi
        session=$1
        ;;
    esac
    shift
  done
  if [[ -n ${ZELLIJ:-} ]]; then
    print -u2 -- "zellij-upgrade: detach first (Ctrl-o then d), then run zellij-upgrade from the shell"
    return 1
  fi
  if ! command -v zellij >/dev/null 2>&1; then
    print -u2 -- "zellij-upgrade: zellij not found"
    return 1
  fi
  if [[ -z $session ]]; then
    if ! session=$(_zellij_pick_session live) && ! session=$(_zellij_pick_session exited); then
      print -u2 -- "zellij-upgrade: no session found"
      return 1
    fi
  fi
  if [[ -z $session || $session == -* || $session == *$'\n'* ]]; then
    print -u2 -- "zellij-upgrade: invalid session name"
    return 1
  fi
  local found=0 live=0 line
  while IFS= read -r line; do
    [[ -n ${line//[[:space:]]/} ]] || continue
    if [[ ${line%% *} == "$session" ]]; then
      found=1
      _zellij_is_exited "$line" || live=1
      break
    fi
  done < <(command zellij list-sessions --no-formatting 2>/dev/null)
  if (( !found )); then
    print -u2 -- "zellij-upgrade: session '$session' not found"
    return 1
  fi
  if (( live )); then
    local clients
    clients=$(command zellij --session "$session" action list-clients 2>/dev/null)
    if (( !assume_yes )); then
      print -u2 -- "zellij-upgrade: upgrading '$session' ends running processes in its panes; commands restart after Enter on resurrection"
      if [[ -n $clients ]]; then
        print -u2 -- "zellij-upgrade: clients may be attached:"
        print -r -- "$clients" >&2
      fi
      local answer
      read -r "answer?Continue? [y/N] "
      [[ $answer == (y|Y|yes|YES) ]] || return 1
    fi
    if ! command zellij --session "$session" action save-session; then
      print -u2 -- "zellij-upgrade: save-session failed"
      return 1
    fi
    if ! command zellij kill-session "$session"; then
      print -u2 -- "zellij-upgrade: kill-session failed"
      return 1
    fi
    local i
    for i in {1..150}; do
      _zellij_session_live "$session" || break
      sleep 0.2
    done
    if _zellij_session_live "$session"; then
      print -u2 -- "zellij-upgrade: timed out waiting for '$session' to stop"
      return 1
    fi
  fi
  (
    local name
    for name in "${_credential_names[@]}"; do
      unset "$name"
    done
    command zellij attach "$session"
  )
}

# attach to the newest live session, or resurrect the newest exited one
_attach_latest_session() {
  local session
  if session=$(_zellij_pick_session live); then
    command zellij attach "$session" && return 0
  fi
  if session=$(_zellij_pick_session exited); then
    command zellij attach "$session" && return 0
  fi
  return 1
}

if [[ -o interactive ]] && command -v zellij >/dev/null 2>&1; then
  if _zellij_version_mismatch; then
    print -u2 -- "zellij: $REPLY; run 'zellij-upgrade' outside zellij to apply the update"
    [[ -z ${ZELLIJ:-} ]] && return 0
  fi
fi

# auto-attach to zellij session on interactive shell startup
# only if we're in a terminal and not already in zellij
if [[ -o interactive ]] && [[ -z ${ZELLIJ:-} ]] && [[ -t 0 && -t 1 ]] && [[ -n ${TERM:-} ]] && [[ "$TERM" != "dumb" ]]; then
  if command -v zellij >/dev/null 2>&1; then
    # active sessions first, then an EXITED one to resurrect; after detach, keep the shell
    if _attach_latest_session; then
      return 0
    fi
    # no sessions exist, create new; keep the shell if creation fails or after detach
    command zellij
  fi
fi
