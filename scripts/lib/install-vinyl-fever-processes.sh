#!/bin/bash

vinyl_fever_gui_pids() {
  local listing pid command line
  if [[ -n "${VF_INSTALL_PS_OUTPUT:-}" ]]; then
    listing="$VF_INSTALL_PS_OUTPUT"
  else
    listing="$(ps -axo pid= -o command=)" || return 1
  fi
  while IFS= read -r line; do
    # ps right-aligns the PID column, so most lines start with spaces; read splits past them.
    read -r pid command <<< "$line"
    [[ "$pid" =~ ^[0-9]+$ ]] || continue
    # Match the executable, not the arguments: a shell or tail whose command line mentions the
    # path isn't the app.
    [[ "${command%%[[:space:]]*}" == *"/VinylFever.app/Contents/MacOS/VinylFever" ]] || continue
    [[ ! "$command" =~ (^|[[:space:]])--poll-listening([[:space:]]|$) ]] || continue
    printf '%s\n' "$pid"
  done <<< "$listing"
}

vinyl_fever_running_count() {
  if [[ -n "${VF_INSTALL_RUNNING_COUNT:-}" ]]; then
    [[ "$VF_INSTALL_RUNNING_COUNT" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$VF_INSTALL_RUNNING_COUNT"
    return
  fi
  local pids
  pids="$(vinyl_fever_gui_pids)" || return 1
  if [[ -n "$pids" ]]; then
    printf '%s\n' "$pids" | wc -l | tr -d ' '
  else
    printf '0\n'
  fi
}

vinyl_fever_confirm_quit() {
  local assume_yes="$1" build="$2" answer host
  if [[ "$assume_yes" == true ]]; then return 0; fi
  if [[ ! -t 0 ]]; then
    echo "Vinyl Fever is running; rerun with --yes to quit it" >&2
    return 1
  fi
  host="$(hostname)"
  printf 'Vinyl Fever is running on %s. Quit it to install %s? [y/N] ' "$host" "$build"
  IFS= read -r answer || answer=""
  if [[ "$answer" =~ ^[Yy]$ ]]; then return 0; fi
  echo "install: cancelled"
  return 1
}
