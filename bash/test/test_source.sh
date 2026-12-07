#!/usr/bin/env bash
# Generated fixtures set variables and exercise the source wrapper at runtime.
# shellcheck disable=SC1090,SC1091,SC2016,SC2154
set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
SOURCE_FILE="$SCRIPT_DIR/../../bin/source-ext"
SOURCE_FILE=$(realpath -m -s -- "$SOURCE_FILE")

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert_eq() {
    [[ "$1" == "$2" ]] || fail "$3: expected [$2], got [$1]"
}

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT

PATH="${SOURCE_FILE%/*}:$PATH"
# shellcheck source=/dev/null
source source-ext || fail 'source source-ext did not install the wrapper'

printf 'TEST: wrapper sources files into the caller and forwards arguments and status\n'
printf '%s\n' 'loaded_value=$1' 'loaded_function() { printf "%s" "$loaded_value"; }' > "$work_dir/plain file"
source "$work_dir/plain file" 'value with spaces' || fail 'ordinary source failed'
assert_eq "$loaded_value" 'value with spaces' 'variable did not reach caller'
assert_eq "$(loaded_function)" 'value with spaces' 'function did not reach caller'
printf 'return 7\n' > "$work_dir/failure"
if source "$work_dir/failure"; then
    fail 'source lost failure status'
else
    assert_eq "$?" 7 'source changed failure status'
fi
(
    cd -- "$work_dir" || exit
    printf 'dash_loaded=yes\n' > ./-config
    source -- ./-config || exit
    [[ "$dash_loaded" == yes ]]
) || fail 'source -- FILE failed'

printf 'TEST: upward lookup selects nearest match, handles root, and preserves file names\n'
mkdir -p "$work_dir/tree/child/grandchild"
printf 'parent_loaded=$1\n' > "$work_dir/tree/config file"
assert_eq "$(source -p "$work_dir/tree/child/grandchild/config file")" "$work_dir/tree/config file" 'ancestor lookup failed'
source -l "$work_dir/tree/child/grandchild/config file" 'parent value' || fail 'upward source failed'
assert_eq "$parent_loaded" 'parent value' 'upward source lost arguments'
printf 'nearest_loaded=yes\n' > "$work_dir/tree/child/config file"
assert_eq "$(source -p "$work_dir/tree/child/grandchild/config file")" "$work_dir/tree/child/config file" 'nearest ancestor was not selected'
assert_eq "$(source -p /missing-source-test-directory/etc)" /etc 'lookup did not reach root'
if source -p "$work_dir/no-such-source-file-$$" >/dev/null; then
    fail 'missing file lookup succeeded'
fi
printf 'path_loaded=yes\n' > "$work_dir/path-config"
PATH="$work_dir:$PATH" source -l path-config || fail 'builtin PATH lookup fallback failed'
assert_eq "$path_loaded" yes 'PATH lookup did not load file'

printf 'TEST: directory loading sorts files, handles special names, and survives cwd changes\n'
mkdir -p "$work_dir/directory/sub"
printf 'load_order+=(first)\ncd /\n' > "$work_dir/directory/01 first"
printf 'load_order+=(second)\n' > "$work_dir/directory/02 \$(touch SHOULD_NOT_EXIST)"
printf 'load_order+=(third)\n' > "$work_dir/directory/sub/03 third"
(
    cd -- "$work_dir" || exit
    load_order=()
    source -d directory || exit
    [[ "${load_order[*]}" == 'first second third' ]]
) || fail 'directory loading changed order or mishandled paths'
[[ ! -e SHOULD_NOT_EXIST ]] || fail 'directory loading interpreted a file name as shell code'
mkdir "$work_dir/empty"
source -d "$work_dir/empty" || fail 'empty directory failed'
mkdir "$work_dir/stop"
printf 'return 9\n' > "$work_dir/stop/01 failure"
printf 'should_not_load=yes\n' > "$work_dir/stop/02 skipped"
if source -d "$work_dir/stop"; then
    fail 'directory loading ignored a failure'
else
    assert_eq "$?" 9 'directory loading changed failure status'
fi
[[ ! -v should_not_load ]] || fail 'directory loading continued after failure'
if source -d "$work_dir/missing" 2>/dev/null; then
    fail 'missing directory succeeded'
fi

(
    # shellcheck disable=SC2317
    find() { return 13; }
    if source -d "$work_dir/empty"; then
        fail 'directory loading ignored a traversal failure'
    else
        assert_eq "$?" 13 'directory loading lost traversal failure status'
    fi
) || fail 'directory traversal failure check failed'

printf 'TEST: caller path and diagnostics identify the calling file, line, and function\n'
printf '%s\n' 'caller_path=$(source -n)' 'caller_function() {' '    source' '}' 'caller_function' > "$work_dir/caller file"
if source "$work_dir/caller file" 2> "$work_dir/error"; then
    fail 'source without FILE succeeded'
else
    assert_eq "$?" 2 'missing FILE status changed'
fi
assert_eq "$caller_path" "$work_dir/caller file" 'caller path is wrong'
assert_eq "$(cat "$work_dir/error")" "ERROR: $work_dir/caller file:3: caller_function: source requires a file" 'caller diagnostic is wrong'
if bash --noprofile --norc -uc 'builtin source "$1"; source' test "$SOURCE_FILE" 2> "$work_dir/error"; then
    fail 'global source without FILE succeeded'
fi
[[ $(cat "$work_dir/error") == *'-bash:'* ]] || fail 'global diagnostic lacks -bash'

printf 'TEST: missing files use caller diagnostics for ordinary, --, and upward sourcing\n'
missing_file="$work_dir/missing source file"
for source_args in '"$1"' '-- "$1"' '-l "$1"'; do
    printf '%s\n' 'missing_caller() {' "    source $source_args" '}' 'missing_caller "$1"' > "$work_dir/missing caller"
    if source "$work_dir/missing caller" "$missing_file" 2> "$work_dir/error"; then
        fail 'sourcing a missing file succeeded'
    else
        assert_eq "$?" 1 'missing file status changed'
    fi
    assert_eq "$(cat "$work_dir/error")" "ERROR: $work_dir/missing caller:2: missing_caller: source file not found: $missing_file" 'missing file diagnostic is wrong'
done
if bash --noprofile --norc -uc 'builtin source "$1"; source "$2"' test "$SOURCE_FILE" "$missing_file" 2> "$work_dir/error"; then
    fail 'global source of missing file succeeded'
fi
[[ $(cat "$work_dir/error") == *'-bash: source file not found:'* ]] || fail 'global missing file diagnostic lacks -bash'

printf 'TEST: standalone lookup and help work; malformed calls return status 2\n'
assert_eq "$("$SOURCE_FILE" -p "$work_dir/tree/child/grandchild/config file")" "$work_dir/tree/child/config file" 'standalone lookup failed'
"$SOURCE_FILE" -h >/dev/null || fail 'standalone help failed'
if "$SOURCE_FILE" "$work_dir/plain file" 2>/dev/null; then
    fail 'standalone loading should require wrapper installation'
fi
for option in -l -d -p -z; do
    if source "$option" 2>/dev/null; then
        fail "invalid call succeeded: $option"
    else
        assert_eq "$?" 2 "invalid call status: $option"
    fi
done

printf 'RESULT: PASS: %s\n' "$0"
