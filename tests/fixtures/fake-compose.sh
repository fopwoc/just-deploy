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
    if [ -f "$state_dir/retry-pulls" ]; then
      [ "$attempts" -ge 3 ]
    fi
    ;;
  up)
    mode=stable
    if [ -f test-mode ]; then
      read -r mode < test-mode
    fi
    printf '%s\n' "$mode" > "$state_dir/active-mode"
    ;;
  down)
    rm -f "$state_dir/active-mode"
    ;;
  config)
    [ -f compose.yaml ]
    ;;
  logs)
    printf '%s\n' 'candidate failure logs'
    ;;
  ps)
    mode=none
    if [ -f "$state_dir/active-mode" ]; then
      read -r mode < "$state_dir/active-mode"
    fi
    case "$*:$mode" in
      *"--quiet"*:stable)
        printf '%s\n' stable-container
        ;;
      *"--quiet"*:restart)
        printf '%s\n' restart-container
        ;;
      *"--quiet"*:one-shot)
        printf '%s\n' app-container job-container
        ;;
      *:stable)
        printf '%s\n' 'NAME    SERVICE    STATUS'
        printf '%s\n' 'stable  app        Up 1 second'
        ;;
      *:restart)
        printf '%s\n' 'NAME     SERVICE    STATUS'
        printf '%s\n' 'restart  app        Up 1 second'
        ;;
      *:one-shot)
        printf '%s\n' 'NAME  SERVICE    STATUS'
        printf '%s\n' 'app   app        Up 1 second'
        printf '%s\n' 'job   job        Exited (0)'
        ;;
    esac
    ;;
  *)
    printf 'Unexpected fake Compose command: %s\n' "$*" >&2
    exit 2
    ;;
esac
