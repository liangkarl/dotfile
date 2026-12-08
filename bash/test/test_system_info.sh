#!/usr/bin/env bash
set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
COMMAND="$SCRIPT_DIR/../../bin/bash-env"
export BASH_CFG="$SCRIPT_DIR/.."
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
export SYS_INFO="$work_dir/info with spaces"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

"$COMMAND" set greeting "O'Reilly \$HOME" || fail 'set failed'
[[ $("$COMMAND" get greeting) == "O'Reilly \$HOME" ]] || fail 'value did not round-trip'
"$COMMAND" set empty '' || fail 'setting empty value failed'
[[ $("$COMMAND" get empty) == '' ]] || fail 'empty value was not preserved'
[[ $("$COMMAND" list) == *"greeting="* ]] || fail 'list omitted value'
"$COMMAND" del greeting || fail 'delete failed'
[[ $("$COMMAND" list) != *"greeting="* ]] || fail 'delete did not remove value'
if "$COMMAND" set 'bad-name' value >/dev/null 2>&1; then
    fail 'invalid name was accepted'
fi
if "$COMMAND" set empty >/dev/null 2>&1; then
    fail 'missing value was accepted'
fi
printf 'RESULT: PASS: %s\n' "$0"
