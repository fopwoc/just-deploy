#!/usr/bin/env bash
set -euo pipefail

test_root="$(mktemp -d "${TMPDIR:-/tmp}/just-deploy-tests.XXXXXX")"
trap 'rm -rf -- "$test_root"' EXIT

export JUST_DEPLOY_TEST_ROOT="$test_root"

ansible-playbook -i localhost, tests/integration/playbook.yml
