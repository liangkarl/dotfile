#!/usr/bin/env bash

# ==============================================================================
# Contextual History Search (CHS) - Production Version
# ==============================================================================
# 【過往坑點全紀錄】
# 坑點 1 (時間戳記污染): HISTTIMEFORMAT 會讓 history 多出日期，導致 awk 匹配錯誤。
#   -> 解法: 使用 `HISTTIMEFORMAT= history` 暫時遮蔽時間輸出。
# 坑點 2 (游標回傳異常): 在 Tmux 等環境下，READLINE_POINT 有時會錯回傳 0。
#   -> 解法: 透過 `if [[ $cursor_pos -eq 0 && ${#current_line} -gt 0 ]]` 手動校正。
# 坑點 3 (歷史未同步): 剛打完的指令還在記憶體，尚未寫入檔案。
#   -> 解法: 直接搜尋目前 shell 的記憶體歷史，避免匯入其他終端的指令。
# 坑點 4 (重複項過多): 歷史紀錄裡有無數個相同的指令，會讓搜尋體驗極差。
#   -> 解法: awk 內先存入陣列，END 區塊倒序輸出並使用 `seen[cmd]++` 去重。
# 坑點 5 (變數命名衝突): awk 內若使用 log 作為變數，會觸發 Fatal Error。
#   -> 解法: Debug 檔案路徑變數改名為 logf。
# 坑點 6 (殭屍快取 Zombie Cache): 如果在上一個 Prompt 放棄搜尋回到空行 (last_result="")，
#   執行新指令後，下一個空行按上，腳本會誤判 current_line("") == last_result("")，
#   導致跳過更新，抓到舊的歷史清單。
#   -> 解法: 額外加入 history 狀態判斷，只要最後一筆 history 變動，強制更新快取及搜尋結果。
# 坑點 7 (HISTCMD 不可靠): 在 bind -x / 某些互動環境下，HISTCMD 可能固定不變，
#   例如 debug 顯示多次按鍵都是 HISTCMD: 1，導致無法偵測新指令已經進入 history。
#   -> 解法: 不再使用 HISTCMD 作為 cache key，改用 `HISTTIMEFORMAT= history 1`
#      取得目前 Bash 記憶體中的最後一筆 history。
# ==============================================================================

# Debug 控制開關 (1: 開啟, 0: 關閉)
CHS_DEBUG=0
CHS_LOG_FILE="/tmp/chs_debug.log"

# 保留 history 的原始輸出供搜尋使用；一般新增只讀取差異及一筆交界紀錄。
_chs_update_history_cache() {
    local state=${1-"$(HISTTIMEFORMAT= builtin history 1)"}
    if [[ ${_chs_cache_ready:-0} == 1 && "$state" == "$_chs_cache_state" &&
          "${HISTSIZE-}" == "$_chs_cache_histsize" ]]; then
        return 0
    fi

    local latest=0
    [[ $state =~ ^[[:space:]]*([0-9]+) ]] && latest=${BASH_REMATCH[1]}
    local delta=$((latest - ${_chs_cache_latest:-0}))
    local limit=5000
    if [[ ${HISTSIZE-} =~ ^[0-9]+$ ]] && ((10#$HISTSIZE < limit)); then
        limit=$((10#$HISTSIZE))
    fi
    local count=5000
    if [[ ${_chs_cache_ready:-0} == 1 && "${HISTSIZE-}" == "$_chs_cache_histsize" &&
          $delta -gt 0 && $delta -lt 5000 ]]; then
        count=$((delta + 1))
    fi

    local -a entries=()
    while :; do
        # 使用 NUL 分隔完整 history 事件，讓多行指令仍算一筆紀錄。
        mapfile -d '' -t entries < <(HISTTIMEFORMAT= builtin history "$count" | awk '
            /^[ \t]*[0-9]+[* \t]+/ {
                if (NR > 1) printf "%s%c", entry, 0;
                entry = $0;
                next;
            }
            { entry = entry "\n" $0; }
            END { if (NR) printf "%s%c", entry, 0; }')

        if [[ $count -eq 5000 ]]; then
            _chs_history_cache=("${entries[@]}")
            break
        fi
        if [[ ${#entries[@]} -eq $count && "${entries[0]}" == "$_chs_cache_state" ]]; then
            _chs_history_cache+=("${entries[@]:1}")
            break
        fi
        # erasedups、刪除或裁切可能改變事件編號，交界不符時改讀完整範圍。
        count=5000
    done

    if [[ $limit -eq 0 ]]; then
        _chs_history_cache=()
    elif [[ ${#_chs_history_cache[@]} -gt $limit ]]; then
        _chs_history_cache=("${_chs_history_cache[@]: -limit}")
    fi
    _chs_cache_histsize=${HISTSIZE-}
    _chs_cache_state=$state
    _chs_cache_latest=$latest
    _chs_cache_ready=1
    return 0
}

_chs_history_prompt() {
    local status=$?
    # 在顯示 prompt 前取得狀態及更新快取，避免按鍵處理期間啟動子 shell。
    local state
    state="$(HISTTIMEFORMAT= builtin history 1)"
    _chs_update_history_cache "$state"
    _chs_prompt_state_ready=1
    _chs_last_pos=-1
    _chs_plain_active=0
    return "$status"
}

# 支援既有的字串及陣列 PROMPT_COMMAND，重複 source 時不重複安裝。
if [[ $(declare -p PROMPT_COMMAND 2>/dev/null) == "declare -a "* ]]; then
    if [[ " ${PROMPT_COMMAND[*]} " != *" _chs_history_prompt "* ]]; then
        PROMPT_COMMAND+=(_chs_history_prompt)
    fi
elif [[ ";${PROMPT_COMMAND-};" != *";_chs_history_prompt;"* ]]; then
    PROMPT_COMMAND="${PROMPT_COMMAND:+$PROMPT_COMMAND;}_chs_history_prompt"
fi

# 純 history 瀏覽一次取一筆，較舊且不在快取內的事件才直接向 Bash 取得。
_chs_plain_history() {
    local direction=$1
    local history_state=$2
    if [[ -z "$READLINE_LINE" || ${_chs_plain_active:-0} != 1 ]]; then
        _chs_plain_latest=0
        if [[ $history_state =~ ^[[:space:]]*([0-9]+) ]]; then
            _chs_plain_latest=${BASH_REMATCH[1]}
        fi
        _chs_plain_event=$((_chs_plain_latest + 1))
    fi

    local target=$_chs_plain_event
    local selected=""
    if [[ "$direction" == "up" ]]; then
        target=$((target - 1))
    else
        target=$((target + 1))
    fi

    if [[ $target -gt $_chs_plain_latest ]]; then
        _chs_plain_event=$((_chs_plain_latest + 1))
        READLINE_LINE=""
    elif [[ $target -gt 0 ]]; then
        local cache_index=$((target - ${_chs_cache_latest:-0} + ${#_chs_history_cache[@]} - 1))
        if [[ ${_chs_cache_ready:-0} == 1 && "$history_state" == "$_chs_cache_state" &&
              $cache_index -ge 0 && $cache_index -lt ${#_chs_history_cache[@]} ]]; then
            selected=${_chs_history_cache[cache_index]}
        fi
        # 驗證事件編號，保留指令本身的前導空白及多行內容。
        if [[ $selected =~ ^[[:blank:]]*([0-9]+)[*[:blank:]][[:blank:]] && ${BASH_REMATCH[1]} -eq $target ]]; then
            READLINE_LINE=${selected:${#BASH_REMATCH[0]}}
            _chs_plain_event=$target
        else
            # history -p 只展開指定的 history 事件，不執行指令。尾端標記保留多行內容。
            # 互動 shell 的 history -p 會先移除最後一筆，於子 shell 加入佔位避免漏掉最新指令。
            selected=$(
                HISTSIZE=-1
                builtin history -s '__chs_history_lookup__'
                builtin history -p "!$target" 2>/dev/null && printf '.'
            ) || return 0
            READLINE_LINE=${selected%$'\n.'}
            _chs_plain_event=$target
        fi
    fi
    READLINE_POINT=${#READLINE_LINE}
    _chs_plain_active=1
    _chs_plain_result=$READLINE_LINE
    _chs_plain_pos=$READLINE_POINT
    _chs_plain_history_state=$history_state
    # 完整 history 瀏覽後，欄位搜尋不應沿用之前的候選。
    _chs_last_pos=-1
    return 0
}

# fzf 沒有提供 query 游標位置，先插入不會與 query 重複的標記供 adapter 定位。
_chs_fzf_edit_action() {
    local operation=$1
    local movement=$2
    local marker_index=0
    local marker=@CHS_CURSOR_0!
    while [[ $FZF_QUERY == *"$marker"* ]]; do
        marker_index=$((marker_index + 1))
        marker=@CHS_CURSOR_$marker_index!
    done
    printf 'put(%s)+transform(_chs_fzf_edit %s %s %s "$FZF_QUERY")' \
        "$marker" "$operation" "$movement" "$marker"
}

# fzf 以 UTF-8 字元移動，Bash 在 C locale 則以位元組計數，輸出動作時統一逐字處理。
_chs_fzf_text_actions() {
    local LC_ALL=C
    local text=$1
    local action=${2:-put}
    local character
    local i
    for ((i=0; i<${#text}; i++)); do
        character=${text:i:1}
        while ((i + 1 < ${#text})) && [[ ${text:i+1:1} == [$'\x80'-$'\xbf'] ]]; do
            i=$((i + 1))
            character+=${text:i:1}
        done
        if [[ $action != put ]]; then
            printf '+%s' "$action"
            continue
        fi
        # 以不同括號包住字元，避免內容變成 fzf 動作語法。
        case $character in
            '('|')') printf '+put[%s]' "$character" ;;
            *) printf '+put(%s)' "$character" ;;
        esac
    done
}

_chs_fzf_edit() {
    local operation=$1
    local movement=$2
    local marker=$3
    local query=$4
    local left=${query%%"$marker"*}
    local right=${query#*"$marker"}
    local READLINE_LINE=$left$right
    local READLINE_POINT=${#left}
    local original_point=$READLINE_POINT
    local i

    # 直接重用 Bash 的移動函式，讓 word / WORD 的分段規則維持一致。
    "$movement"
    if [[ $operation == move || $READLINE_POINT -eq $original_point ]]; then
        printf 'backward-delete-char'
        for ((i=1; i<${#marker}; i++)); do printf '+backward-delete-char'; done
        if [[ $READLINE_POINT -lt $original_point ]]; then
            _chs_fzf_text_actions "${READLINE_LINE:READLINE_POINT:original_point-READLINE_POINT}" backward-char
        else
            _chs_fzf_text_actions "${READLINE_LINE:original_point:READLINE_POINT-original_point}" forward-char
        fi
    else
        local start=$READLINE_POINT
        local end=$original_point
        if [[ $start -gt $end ]]; then
            start=$original_point
            end=$READLINE_POINT
        fi
        local removed=${READLINE_LINE:start:end-start}
        local remaining=${READLINE_LINE:0:start}${READLINE_LINE:end}
        # 透過 kill-line 設定 fzf 的刪除緩衝區，讓 Alt+V 能 yank 回刪除的區段。
        printf 'clear-query'
        _chs_fzf_text_actions "$removed"
        printf '+beginning-of-line+kill-line'
        _chs_fzf_text_actions "$remaining"
        printf '+beginning-of-line'
        _chs_fzf_text_actions "${remaining:0:start}" forward-char
    fi
}

# Tab 依高亮項目補齊 query 的下一個空白分隔欄位。
_chs_fzf_complete_field() {
    local selected=$1
    local query=$2
    local remaining=${selected:${#query}}

    if [[ $selected == "$query"* && $remaining =~ ^[[:space:]]*[^[:space:]]+[[:space:]]* ]]; then
        query+=${BASH_REMATCH[0]}
    fi
    printf '%s' "$query"
}

# Ctrl+R 沿用 fzf 的完整 history 清單，僅套用自訂的 query 編輯按鍵。
_chs_fzf_history() {
    # 依匹配分數排序，讓較強的前綴匹配排在近期的弱匹配之前供 Tab 補齊。
    local FZF_CTRL_R_OPTS="${FZF_CTRL_R_OPTS-} $(cat <<'FZF_OPTIONS'
--height=50% --layout=reverse --no-multi --sort --no-print-query --delimiter='\t' --with-shell='bash -c'
--bind='up:up,down:down,alt-k:up,alt-j:down,ctrl-c:become(printf "0\\t%s" "$FZF_QUERY")'
--bind='tab:transform-query(_chs_fzf_complete_field {s2..} "$FZF_QUERY")'
--bind='alt-h:backward-char,alt-l:forward-char,alt-v:yank,ctrl-u:unix-line-discard,ctrl-k:kill-line'
--bind='alt-b:transform(_chs_fzf_edit_action move _word_move_back),alt-left:transform(_chs_fzf_edit_action move _word_move_back)'
--bind='alt-w:transform(_chs_fzf_edit_action move _word_move_forward),alt-right:transform(_chs_fzf_edit_action move _word_move_forward)'
--bind='alt-B:transform(_chs_fzf_edit_action move _bigword_move_back),alt-shift-left:transform(_chs_fzf_edit_action move _bigword_move_back)'
--bind='alt-W:transform(_chs_fzf_edit_action move _bigword_move_forward),alt-shift-right:transform(_chs_fzf_edit_action move _bigword_move_forward)'
--bind='alt-backspace:transform(_chs_fzf_edit_action delete _word_move_back)'
--bind='alt-d:transform(_chs_fzf_edit_action delete _word_move_forward),alt-delete:transform(_chs_fzf_edit_action delete _word_move_forward)'
--bind='alt-D:transform(_chs_fzf_edit_action delete _bigword_move_forward),alt-shift-delete:transform(_chs_fzf_edit_action delete _bigword_move_forward)'
--bind='ctrl-a:beginning-of-line,ctrl-e:end-of-line'
FZF_OPTIONS
)"
    local -a editing_functions=(
        _chs_fzf_complete_field _chs_fzf_edit_action _chs_fzf_edit _chs_fzf_text_actions
        _word_move_back _word_move_forward _bigword_move_back _bigword_move_forward
    )
    # widget 在目前 shell 執行，讓它原有的 history 刪除動作也能同步到記憶體。
    # Ctrl+C 加上編號欄位，交由 widget 使用與選取項目相同的方式回填 query。
    export -f "${editing_functions[@]}"
    __fzf_history__
    local status=$?
    export -n -f "${editing_functions[@]}"
    if [[ $status -eq 0 ]]; then
        READLINE_POINT=${#READLINE_LINE}
    fi
    return "$status"
}

# 依原始輸入的前後綴建立匹配清單，保持倒序及去重。
_chs_build_match_list() {
    local history_state=$1
    _chs_match_list=()
    _chs_update_history_cache "$history_state"
    mapfile -t _chs_match_list < <(
        if [[ ${#_chs_history_cache[@]} -gt 0 ]]; then
            printf '%s\n' "${_chs_history_cache[@]}"
        fi | CHS_ORIG="$_chs_orig_line" CHS_PREFIX="$_chs_orig_prefix" CHS_SUFFIX="$_chs_orig_suffix" awk \
        -v dbg="$CHS_DEBUG" \
        -v logf="$CHS_LOG_FILE" '
        # ENVIRON 保留輸入的反斜線，避免 awk -v 把 shell 路徑當成跳脫字元。
        BEGIN { orig = ENVIRON["CHS_ORIG"]; pref = ENVIRON["CHS_PREFIX"]; suff = ENVIRON["CHS_SUFFIX"]; }
        {
            sub(/\r$/, ""); # Clear \r
            sub(/^[ \t]*[0-9]+[* \t]+/, ""); # Remove history number and optional star
            if ($0 == "" || $0 == orig) next;
            lines[count++] = $0;
        }
        END {
            for (i = count - 1; i >= 0; i--) {
                cmd = lines[i];
                if (seen[cmd]++) continue;

                is_match = 0;
                if (suff != "") {
                    if (index(cmd, pref) == 1 && substr(cmd, length(cmd)-length(suff)+1) == suff) is_match = 1;
                } else {
                    if (index(cmd, pref) == 1) is_match = 1;
                }

                if (is_match) {
                    print cmd;
                    if (dbg == 1) print "  -> [MATCH]: " cmd >> logf;
                }
            }
        }')
}

# 重用 WORD 移動規則，每次只補一個欄位，保留游標右方原始內容。
_chs_candidate_prefix() {
    # WORD 移動以位元組計數，切割候選時必須使用相同 locale。
    local LC_ALL=C
    local READLINE_LINE=$1 READLINE_POINT=${#_chs_orig_prefix}
    _bigword_move_forward
    _chs_candidate=${READLINE_LINE:0:READLINE_POINT}
}

_context_history_search() {
    local direction=$1 current_line=$READLINE_LINE cursor_pos=$READLINE_POINT
    local mode=field
    if [[ $direction == full-* ]]; then
        mode=full
        direction=${direction#full-}
    fi
    local current_history_state
    if [[ $- == *i* && ${_chs_prompt_state_ready:-0} == 1 ]]; then
        current_history_state=$_chs_cache_state
    else
        current_history_state="$(HISTTIMEFORMAT= history 1)"
    fi

    if [[ -z $current_line || ( ${_chs_plain_active:-0} == 1 &&
          $current_line == "$_chs_plain_result" && $cursor_pos == "$_chs_plain_pos" &&
          $current_history_state == "$_chs_plain_history_state" ) ]]; then
        _chs_plain_history "$direction" "$current_history_state"
        return 0
    fi
    _chs_plain_active=0

    # 輸入、游標、history 或模式變動才重建；空清單同樣保留快取。
    if [[ $current_line != "${_chs_last_result-}" || $cursor_pos != "${_chs_last_pos-}" ||
          $current_history_state != "${_chs_last_history_state-}" || $mode != "${_chs_mode-}" ]]; then
        _chs_orig_line=$current_line
        _chs_orig_prefix=${current_line:0:cursor_pos}
        _chs_orig_suffix=${current_line:cursor_pos}
        _chs_last_history_state=$current_history_state
        _chs_index=-1
        _chs_mode=$mode
        _chs_build_match_list "$current_history_state"
        _chs_candidates=()

        local selected candidate _chs_candidate=""
        local -A seen=()
        for selected in "${_chs_match_list[@]}"; do
            [[ -n $_chs_orig_suffix ]] && selected=${selected:0:${#selected}-${#_chs_orig_suffix}}
            if [[ $mode == full ]]; then
                candidate=$selected
            else
                _chs_candidate_prefix "$selected"
                candidate=$_chs_candidate
            fi
            [[ -z $candidate || $candidate == "$_chs_orig_prefix" ]] && continue
            [[ -v 'seen[$candidate]' ]] && continue
            seen[$candidate]=1
            _chs_candidates+=("$candidate")
        done
    fi

    local count=${#_chs_candidates[@]} target=$_chs_index
    if ((count > 0)); then
        if [[ $direction == up ]]; then
            target=$((target + 1))
            ((target >= count)) && target=$((count - 1))
        elif ((target < 0)); then
            target=$((count - 1))
        elif ((target > 0)) || [[ $mode == full ]]; then
            target=$((target - 1))
        fi

        _chs_index=$target
        if ((target < 0)); then
            READLINE_LINE=$_chs_orig_line
            READLINE_POINT=${#_chs_orig_prefix}
        else
            READLINE_LINE=${_chs_candidates[target]}$_chs_orig_suffix
            READLINE_POINT=${#_chs_candidates[target]}
        fi
    fi
    _chs_last_result=$READLINE_LINE
    _chs_last_pos=$READLINE_POINT
    return 0
}

# 輔助 Function 與綁定
_chs_up() { _context_history_search "up"; }
_chs_down() { _context_history_search "down"; }
_chs_full_up() { _context_history_search "full-up"; }
_chs_full_down() { _context_history_search "full-down"; }

# ---------------------------------------------------------

# Move backward by word, whitespace, or symbol
_word_move_back() {
    local left=${READLINE_LINE:0:READLINE_POINT}
    local match

    if [[ $left =~ [[:space:]]+$ ]]; then
        match=${BASH_REMATCH[0]}
    elif [[ $left =~ [[:alnum:]_]+$ ]]; then
        match=${BASH_REMATCH[0]}
    elif [[ $left =~ [^[:alnum:]_[:space:]]+$ ]]; then
        match=${BASH_REMATCH[0]}
    else
        return
    fi

    READLINE_POINT=$((READLINE_POINT - ${#match}))
}

# Move forward by word, whitespace, or symbol
_word_move_forward() {
    local right=${READLINE_LINE:READLINE_POINT}
    local match

    if [[ $right =~ ^[[:space:]]+ ]]; then
        match=${BASH_REMATCH[0]}
    elif [[ $right =~ ^[[:alnum:]_]+ ]]; then
        match=${BASH_REMATCH[0]}
    elif [[ $right =~ ^[^[:alnum:]_[:space:]]+ ]]; then
        match=${BASH_REMATCH[0]}
    else
        return
    fi

    READLINE_POINT=$((READLINE_POINT + ${#match}))
}

# Move backward by whitespace-separated WORD
_bigword_move_back() {
    local LC_ALL=C
    local left=${READLINE_LINE:0:READLINE_POINT}

    if [[ $left =~ [^[:space:]]*[[:space:]]*$ ]]; then
        READLINE_POINT=$((READLINE_POINT - ${#BASH_REMATCH[0]}))
    fi
}

# Move forward by whitespace-separated WORD
_bigword_move_forward() {
    local LC_ALL=C
    local right=${READLINE_LINE:READLINE_POINT}

    if [[ $right =~ ^[[:space:]]*[^[:space:]]* ]]; then
        READLINE_POINT=$((READLINE_POINT + ${#BASH_REMATCH[0]}))
    fi
}

# Mark region for Readline kill-region
_mark_region() {
    local point=$READLINE_POINT

    "$@"

    READLINE_MARK=$READLINE_POINT
    READLINE_POINT=$point
}

# Character navigation
bind '"\eh": backward-char'                  # alt + h
bind '"\el": forward-char'                   # alt + l

# History navigation
if declare -F __fzf_history__ >/dev/null; then
    bind -m emacs-standard -x '"\C-r": _chs_fzf_history'
    bind -m vi-command -x '"\C-r": _chs_fzf_history'
    bind -m vi-insert -x '"\C-r": _chs_fzf_history'
fi

bind '"\C-p": previous-history'
bind '"\C-n": next-history'

bind -x '"\ep": _chs_full_up'                # alt + p
bind -x '"\en": _chs_full_down'              # alt + n
bind -x '"\ek": _chs_up'                     # alt + k
bind -x '"\ej": _chs_down'                   # alt + j

# Undo
bind '"\ez": undo'                           # alt + z
bind '"\ev": yank'                           # alt + v

# Word navigation (segment)
bind -x '"\e[1;3D": _word_move_back'         # alt + LT
bind -x '"\e[1;3C": _word_move_forward'      # alt + RT
bind -x '"\eb": _word_move_back'             # alt + b
bind -x '"\ew": _word_move_forward'          # alt + w

# WORD navigation (whitespace-separated)
bind -x '"\e[1;4D": _bigword_move_back'      # alt + shift + LT
bind -x '"\e[1;4C": _bigword_move_forward'   # alt + shift + RT
bind -x '"\eB": _bigword_move_back'          # alt + B
bind -x '"\eW": _bigword_move_forward'       # alt + W

# Internal bindings for kill-region
bind -x '"\e[9001~": _mark_region _word_move_back'
bind -x '"\e[9002~": _mark_region _word_move_forward'
bind -x '"\e[9003~": _mark_region _bigword_move_forward'
bind    '"\e[9004~": kill-region'

# Word deletion (segment)
bind '"\e\177":  "\e[9001~\e[9004~"'   # alt + BS
bind '"\e[3;3~": "\e[9002~\e[9004~"'   # alt + DEL
bind '"\ed":     "\e[9002~\e[9004~"'   # alt + d

# WORD deletion (whitespace-separated)
bind '"\e[127;4u": unix-word-rubout'    # alt + shift + BS
bind '"\e[3;4~": "\e[9003~\e[9004~"'   # alt + shift + DEL
bind '"\eD":     "\e[9003~\e[9004~"'   # alt + D

# Line deletion (kill)
bind '"\C-u": unix-line-discard'
bind '"\C-k": kill-line'
