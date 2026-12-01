#!/bin/bash
set -eu

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
log_file=$(mktemp "${TMPDIR:-/tmp}/jcore-verify.XXXXXX")
trap 'rm -f -- "$log_file"' EXIT

failed=0
run_check() {
  if "$@" >"$log_file" 2>&1; then
    printf 'PASS %s\n' "$*"
  else
    printf 'FAIL %s\n' "$*" >&2
    cat "$log_file" >&2
    failed=1
  fi
}

cd -- "$repo_root/dart"
run_check dart test --reporter failures-only
run_check dart analyze --fatal-infos

exit "$failed"
