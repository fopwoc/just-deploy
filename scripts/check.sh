#!/usr/bin/env bash
set -euo pipefail

ansible-lint
ansible-playbook --syntax-check -i example/inventory.ini example/playbook.yml
tests/run.sh
