#!/bin/sh
set -eu

state_dir=${JUST_DEPLOY_TEST_STATE:?}
mkdir -p "$state_dir"
printf '%s\n' "$*" >> "$state_dir/calls"

case "$1" in
  pull)
    attempts=0
    if [ -f "$state_dir/pull-attempts" ]; then
      read -r attempts < "$state_dir/pull-attempts"
    fi
    attempts=$((attempts + 1))
    printf '%s\n' "$attempts" > "$state_dir/pull-attempts"
    [ "$attempts" -ge 3 ]
    ;;
  up|down|config)
    ;;
  ps)
    if [ -f "$state_dir/restart-loop" ]; then
      case "$*" in
        *"--status running"*)
          ;;
        *"--quiet"*)
          printf '%s\n' candidate-container-id
          ;;
        *)
          printf '%s\n' 'NAME       SERVICE    STATUS'
          printf '%s\n' 'candidate  service    Restarting (1) 1 second ago'
          ;;
      esac
    else
      case "$*" in
        *"--quiet"*)
          printf '%s\n' candidate-container-id
          ;;
        *)
          printf '%s\n' 'NAME       SERVICE    STATUS'
          printf '%s\n' 'candidate  service    Up 1 second'
          ;;
      esac
    fi
    ;;
  *)
    printf 'Unexpected fake Compose command: %s\n' "$*" >&2
    exit 2
    ;;
esac
