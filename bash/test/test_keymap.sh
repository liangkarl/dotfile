#!/usr/bin/env bash
set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert_line() {
    [[ $READLINE_LINE == "$1" && $READLINE_POINT -eq ${#1} ]] ||
        fail "expected [$1|], got [$READLINE_LINE] at $READLINE_POINT"
}

# bind 需要互動的 Readline；函式行為另外用乾淨的記憶體 history 驗證。
bind() { :; }
source "$SCRIPT_DIR/../init/30_keymap.bash"
set +o history
HISTSIZE=100
HISTFILE=/dev/null
history -c
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
cd "$work_dir" || exit 1

reset_search() {
    _chs_last_pos=-1
    _chs_plain_active=0
    READLINE_LINE=$1
    READLINE_POINT=${#1}
}
seed_history() {
    history -c
    history -s 'aaa xxx ddd'
    history -s 'aaa bbb ccc'
    _chs_cache_ready=0
}

# 空清單也要快取；輸入或 prompt 變動後才重新搜尋。
(
    searches=0
    _chs_build_match_list() { searches=$((searches + 1)); _chs_match_list=(); }
    reset_search 'unmatched command'
    _chs_up
    _chs_up
    _chs_down
    assert_line 'unmatched command'
    [[ $searches -eq 1 ]] || fail 'empty history results were not cached'
    READLINE_LINE+='x'
    READLINE_POINT=${#READLINE_LINE}
    _chs_up
    assert_line 'unmatched commandx'
    [[ $searches -eq 2 ]] || fail 'editing did not invalidate history results'
    _chs_history_prompt
    _chs_down
    [[ $searches -eq 3 ]] || fail 'prompt did not invalidate history results'
) || exit 1

# 相同前綴的檔案及 programmable completion 不得混入 history 欄位候選。
touch aaa_file
_provider() { touch "$work_dir/provider_called"; COMPREPLY=(zzz); }
complete -F _provider aaa
seed_history
reset_search aaa
_chs_up
assert_line 'aaa bbb'
_chs_up
assert_line 'aaa xxx'
_chs_up
assert_line 'aaa xxx'
_chs_down
assert_line 'aaa bbb'
_chs_down
assert_line 'aaa bbb'
_chs_up
assert_line 'aaa xxx'
[[ ${#_chs_candidates[@]} -eq 2 ]] || fail 'non-history candidates entered field search'
[[ ! -e $work_dir/provider_called ]] || fail 'history search invoked a completion provider'

# Space 接受欄位後，下一次 history 搜尋才補下一欄。
READLINE_LINE+=' '
READLINE_POINT=${#READLINE_LINE}
_chs_up
assert_line 'aaa xxx ddd'
_chs_up
assert_line 'aaa xxx ddd'
reset_search 'aaa b'
_chs_up
assert_line 'aaa bbb'
_chs_up
assert_line 'aaa bbb'

# Down 也能直接開始瀏覽 history 欄位。
reset_search 'aaa '
_chs_down
assert_line 'aaa xxx'
_chs_down
assert_line 'aaa bbb'
_chs_down
assert_line 'aaa bbb'
_chs_up
assert_line 'aaa xxx'
_chs_up
assert_line 'aaa xxx'
[[ ! -e $work_dir/provider_called ]] || fail 'empty-field search invoked a completion provider'

# 沒有 history 匹配時，即使有 Bash 候選也保留輸入及游標。
reset_search 'aaa z'
_chs_up
assert_line 'aaa z'
_chs_down
assert_line 'aaa z'
reset_search 'aaa z suffix'
READLINE_POINT=5
_chs_up
[[ $READLINE_LINE == 'aaa z suffix' && $READLINE_POINT == 5 ]] || fail 'unmatched search moved input or cursor'
[[ ! -e $work_dir/provider_called ]] || fail 'unmatched history search invoked a completion provider'

# 完整 history 搜尋仍只回填匹配的完整指令。
reset_search aaa
_chs_full_up
assert_line 'aaa bbb ccc'
_chs_full_up
assert_line 'aaa xxx ddd'
_chs_full_up
assert_line 'aaa xxx ddd'
_chs_full_down
assert_line 'aaa bbb ccc'
_chs_full_down
assert_line aaa

# 空 prompt 的 history 瀏覽維持完整指令。
reset_search ''
_chs_up
assert_line 'aaa bbb ccc'
_chs_up
assert_line 'aaa xxx ddd'
_chs_down
assert_line 'aaa bbb ccc'
_chs_down
assert_line ''

# 相同欄位的多筆完整 history 只產生一個候選。
(
    history -c
    history -s 'aaa bbb ddd'
    history -s 'aaa bbb ccc'
    _chs_cache_ready=0
    reset_search aaa
    _chs_up
    assert_line 'aaa bbb'
    [[ ${#_chs_candidates[@]} -eq 1 ]] || fail 'duplicate fields were not removed'
    _chs_up
    _chs_down
    assert_line 'aaa bbb'
) || exit 1

# 新 history 記錄也必須使先前的空結果失效。
(
    reset_search 'aaa z'
    _chs_up
    assert_line 'aaa z'
    history -s 'aaa zzz terminal'
    _chs_up
    assert_line 'aaa zzz'
) || exit 1

# 游標右側的原始內容及 UTF-8 欄位保持完整。
history -c
history -s 'aaa bbb ddd'
_chs_cache_ready=0
reset_search 'aaa ddd'
READLINE_POINT=3
_chs_up
[[ $READLINE_LINE == 'aaa bbb ddd' && $READLINE_POINT == 7 ]] || fail 'suffix changed'

history -c
history -s 'aaa 中文 末尾'
_chs_cache_ready=0
reset_search aaa
_chs_up
assert_line 'aaa 中文'
READLINE_LINE+=' '
READLINE_POINT=${#READLINE_LINE}
_chs_up
assert_line 'aaa 中文 末尾'

history -c
history -s 'cat file\ one tail'
_chs_cache_ready=0
reset_search 'cat file\ o'
_chs_up
assert_line 'cat file\ one'

printf 'RESULT: PASS: %s\n' "$0"
