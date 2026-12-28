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

# Match the Rust build hook's lookup when Rustup is installed outside PATH.
if ! command -v cargo >/dev/null && [[ -x "${HOME:-}/.cargo/bin/cargo" ]]; then
  export PATH="$HOME/.cargo/bin:$PATH"
fi
cd -- "$repo_root/rust/client"
run_check cargo test --release --locked
run_check cargo test --release --locked --features rust-only

cd -- "$repo_root/rust/server"
run_check cargo test --release --locked

cd -- "$repo_root/dart"
run_check dart test --reporter failures-only
run_check dart analyze --fatal-infos

exit "$failed"
