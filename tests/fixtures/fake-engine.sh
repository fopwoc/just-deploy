#!/bin/sh
set -eu

state_dir=${JUST_DEPLOY_TEST_STATE:?}
mkdir -p "$state_dir"
printf '%s\n' "$*" >> "$state_dir/engine-calls"

case "$1 $2" in
  "image tag")
    ;;
  inspect*)
    shift
    restart_count=0
    case " $* " in
      *" restart-container "*)
        inspections=0
        if [ -f "$state_dir/restart-inspections" ]; then
          read -r inspections < "$state_dir/restart-inspections"
        fi
        inspections=$((inspections + 1))
        printf '%s\n' "$inspections" > "$state_dir/restart-inspections"
        if [ "$inspections" -gt 1 ]; then
          restart_count=1
        fi
        ;;
    esac

    first=true
    printf '['
    for container_id in "$@"; do
      if [ "$first" = true ]; then
        first=false
      else
        printf ','
      fi

      case "$container_id" in
        stable-container)
          image=sha256:old-image
          reference=example.invalid/just-deploy-test:latest
          service=app
          status=running
          exit_code=0
          count=0
          ;;
        restart-container)
          image=sha256:new-image
          reference=example.invalid/just-deploy-test:latest
          service=app
          status=running
          exit_code=0
          count=$restart_count
          ;;
        app-container)
          image=sha256:app-image
          reference=example.invalid/just-deploy-app:latest
          service=app
          status=running
          exit_code=0
          count=0
          ;;
        job-container)
          image=sha256:job-image
          reference=example.invalid/just-deploy-job:latest
          service=job
          status=exited
          exit_code=0
          count=0
          ;;
        *)
          printf 'Unexpected container ID: %s\n' "$container_id" >&2
          exit 2
          ;;
      esac

      printf '{"Id":"%s","Image":"%s","Name":"%s","RestartCount":%s,"Config":{"Image":"%s","Labels":{"com.docker.compose.service":"%s"}},"State":{"Status":"%s","ExitCode":%s}}' \
        "$container_id" "$image" "$container_id" "$count" "$reference" \
        "$service" "$status" "$exit_code"
    done
    printf ']\n'
    ;;
  *)
    printf 'Unexpected fake container engine command: %s\n' "$*" >&2
    exit 2
    ;;
esac
