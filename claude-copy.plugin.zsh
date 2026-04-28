# claude-copy: copy readable Claude CLI conversations from local session JSONL.
# Copyright 2026 Rayn
# SPDX-License-Identifier: Apache-2.0

_claude_copy_usage() {
  cat <<'EOF'
Usage: claude-copy [SESSION_INDEX] [options]

Session selection:
  claude-copy                  Copy the latest session for current directory
  claude-copy --last           Copy the latest session for current directory
  claude-copy 2                Copy the second most recent session for current directory
  claude-copy --session ID     Copy session by full id or unambiguous prefix
  claude-copy --list           List recent sessions for current directory
  claude-copy --global         Search all sessions instead of current directory
  claude-copy --reindex        Rebuild the session cache
  claude-copy --no-cache       Scan sessions without reading or writing cache

Message selection:
  --user                      Copy only user messages
  --assistant                 Copy only assistant messages
  --turn N                    Copy turn N
  --from N --to M             Copy inclusive turn range
  --with-tools                Include tool use and tool result blocks
  -o PATH, --output PATH      Write Markdown to PATH instead of copying

Other:
  --help                      Show this help

Environment:
  CLAUDE_HOME                  Defaults to ~/.claude
  CLAUDE_COPY_CACHE_FILE       Defaults to /tmp/claude-copy-index-$USER.tsv
  CLAUDE_COPY_CLIPBOARD=stdout Print instead of copying, useful for tests
EOF
}

_claude_copy_projects_root() {
  print -r -- "${CLAUDE_HOME:-$HOME/.claude}/projects"
}

_claude_copy_require_jq() {
  if ! command -v jq >/dev/null 2>&1; then
    print -u2 "claude-copy: jq is required"
    return 1
  fi
}

_claude_copy_session_id() {
  jq -r 'select(.sessionId != null) | .sessionId // empty' "$1" 2>/dev/null | head -n 1
}

_claude_copy_session_cwd() {
  jq -r 'select(.cwd != null) | .cwd // empty' "$1" 2>/dev/null | head -n 1
}

_claude_copy_cache_file() {
  print -r -- "${CLAUDE_COPY_CACHE_FILE:-/tmp/claude-copy-index-${USER:-user}.tsv}"
}

_claude_copy_file_mtime() {
  if stat -f %m "$1" >/dev/null 2>&1; then
    stat -f %m "$1"
  else
    stat -c %Y "$1"
  fi
}

_claude_copy_now_epoch() {
  date +%s
}

_claude_copy_scan_index() {
  emulate -L zsh
  setopt nullglob
  local root="$(_claude_copy_projects_root)"
  local -a files
  local file mtime id cwd
  [[ -d "$root" ]] || return 0
  files=("$root"/**/*.jsonl(.om))
  for file in "${files[@]}"; do
    mtime="$(_claude_copy_file_mtime "$file")"
    id="$(_claude_copy_session_id "$file")"
    cwd="$(_claude_copy_session_cwd "$file")"
    [[ -n "$id" ]] || id="<unknown>"
    printf "%s\t%s\t%s\t%s\n" "$mtime" "$id" "$cwd" "$file"
  done
}

_claude_copy_rebuild_cache() {
  local cache_file="$(_claude_copy_cache_file)"
  local cache_dir="${cache_file:h}"
  local tmp_file
  mkdir -p "$cache_dir" 2>/dev/null || return 1
  tmp_file="$(mktemp "${cache_file}.XXXXXX")" || return 1
  _claude_copy_scan_index > "$tmp_file"
  chmod 600 "$tmp_file" 2>/dev/null || true
  mv "$tmp_file" "$cache_file"
}

_claude_copy_cache_is_fresh() {
  local cache_file="$(_claude_copy_cache_file)"
  local max_age="${CLAUDE_COPY_CACHE_TTL:-600}"
  local now cache_mtime
  [[ -s "$cache_file" ]] || return 1
  now="$(_claude_copy_now_epoch)"
  cache_mtime="$(_claude_copy_file_mtime "$cache_file")"
  (( now - cache_mtime <= max_age ))
}

_claude_copy_index_rows() {
  local use_cache="$1" force_reindex="$2"
  local cache_file="$(_claude_copy_cache_file)"

  if (( ! use_cache )); then
    _claude_copy_scan_index
    return
  fi

  if (( force_reindex )) || ! _claude_copy_cache_is_fresh; then
    _claude_copy_rebuild_cache || return $?
  fi

  [[ -f "$cache_file" ]] && cat "$cache_file"
}

_claude_copy_find_projects() {
  local scope_cwd="$1" use_cache="$2" force_reindex="$3"
  local -a files filtered
  local row mtime id session_cwd file

  if [[ -n "$scope_cwd" ]]; then
    while IFS=$'\t' read -r mtime id session_cwd file; do
      [[ "$session_cwd" == "$scope_cwd" ]] && filtered+=("$file")
    done < <(_claude_copy_index_rows "$use_cache" "$force_reindex")
    files=("${filtered[@]}")
  else
    while IFS=$'\t' read -r mtime id session_cwd file; do
      [[ -n "$file" ]] && files+=("$file")
    done < <(_claude_copy_index_rows "$use_cache" "$force_reindex")
  fi

  (( ${#files[@]} == 0 )) || print -rl -- "${files[@]}"
}

_claude_copy_list_projects() {
  local scope_cwd="$1" use_cache="$2" force_reindex="$3"
  local i=1 row mtime id cwd file
  _claude_copy_index_rows "$use_cache" "$force_reindex" | while IFS=$'\t' read -r mtime id cwd file; do
    [[ -n "$scope_cwd" && "$cwd" != "$scope_cwd" ]] && continue
    [[ -n "$id" ]] || id="<unknown>"
    printf "%d\t%s\t%s\t%s\n" "$i" "$id" "$cwd" "$file"
    i=$((i + 1))
  done
}

_claude_copy_resolve_session_by_index() {
  local index="$1" scope_cwd="$2" use_cache="$3" force_reindex="$4" file
  if ! [[ "$index" == <-> ]] || (( index < 1 )); then
    print -u2 "claude-copy: recent session index must be >= 1"
    return 2
  fi

  file="$(_claude_copy_find_projects "$scope_cwd" "$use_cache" "$force_reindex" | sed -n "${index}p")"
  if [[ -z "$file" ]]; then
    if [[ -n "$scope_cwd" ]]; then
      print -u2 "claude-copy: no Claude session found for current directory index $index"
      print -u2 "claude-copy: use --global to search all sessions"
    else
      print -u2 "claude-copy: no Claude session found for index $index"
    fi
    return 1
  fi

  print -r -- "$file"
}

_claude_copy_resolve_session_by_id() {
  local query="$1" scope_cwd="$2" use_cache="$3" force_reindex="$4" file id
  local -a matches

  while IFS= read -r file; do
    id="$(_claude_copy_session_id "$file")"
    if [[ "$id" == "$query" || "$id" == "$query"* ]]; then
      matches+=("$file")
    fi
  done < <(_claude_copy_find_projects "$scope_cwd" "$use_cache" "$force_reindex")

  if (( ${#matches[@]} == 0 )); then
    if [[ -n "$scope_cwd" ]]; then
      print -u2 "claude-copy: no current-directory session matched id prefix: $query"
      print -u2 "claude-copy: use --global --session $query to search all sessions"
    else
      print -u2 "claude-copy: no session matched id prefix: $query"
    fi
    return 1
  fi

  if (( ${#matches[@]} > 1 )); then
    print -u2 "claude-copy: Multiple sessions matched id prefix: $query"
    for file in "${matches[@]}"; do
      id="$(_claude_copy_session_id "$file")"
      print -u2 "  $id  $file"
    done
    return 1
  fi

  print -r -- "${matches[1]}"
}

_claude_copy_render_session() {
  local file="$1" role_filter="$2" from_turn="$3" to_turn="$4" include_tools="$5"

  jq -r -s \
    --arg role_filter "$role_filter" \
    --argjson from_turn "$from_turn" \
    --argjson to_turn "$to_turn" \
    --argjson include_tools "$include_tools" '
      def resolved_turn($turn; $max_turn):
        if $turn < 0 then
          ($max_turn + $turn + 1)
        else
          $turn
        end;

      def text_content($row):
        if ($row.message.content | type) == "string" then
          $row.message.content
        elif ($row.message.content | type) == "array" then
          [
            $row.message.content[]?
            | select(.type == "text")
            | .text
          ] | join("\n")
        else
          ""
        end;

      def tool_result_text($block):
        if ($block.content | type) == "string" then
          $block.content
        elif ($block.content | type) == "array" then
          [
            $block.content[]?
            | if type == "string" then
                .
              elif .type == "text" then
                .text
              else
                empty
              end
          ] | join("\n")
        elif $block.content == null then
          ""
        else
          ($block.content | tostring)
        end;

      def tool_use_items($row; $turn):
        [
          $row.message.content[]?
          | select(.type == "tool_use")
          | {
              turn: $turn,
              role: "tool",
              text: (
                "## Tool Use: " + (.name // "tool") + "\n\n" +
                "```json\n" + ((.input // {}) | tojson) + "\n```\n"
              )
            }
        ];

      def tool_result_items($row; $turn):
        [
          $row.message.content[]?
          | select(.type == "tool_result")
          | {
              turn: $turn,
              role: "tool",
              text: (
                "## Tool Result" +
                (if .is_error == true then " (error)" else "" end) +
                "\n\n```text\n" + tool_result_text(.) + "\n```\n"
              )
            }
        ];

      reduce .[] as $row (
        {turn: 0, out: []};
        if ($row.type == "user" and $row.message.role == "user") then
          (text_content($row)) as $text
          | if $text != "" then
              .turn += 1
              | .out += [{turn: .turn, role: "user", text: $text}]
            elif ($include_tools == 1 and .turn > 0) then
              .out += tool_result_items($row; .turn)
            else
              .
            end
        elif ($row.type == "assistant" and $row.message.role == "assistant" and .turn > 0) then
          (text_content($row)) as $text
          | if $text != "" then
              .out += [{turn: .turn, role: "assistant", text: $text}]
            else
              .
            end
          | if $include_tools == 1 then
              .out += tool_use_items($row; .turn)
            else
              .
            end
        else
          .
        end
      )
      | . as $state
      | (resolved_turn($from_turn; $state.turn)) as $resolved_from
      | (resolved_turn($to_turn; $state.turn)) as $resolved_to
      | $state.out[]
      | select(
          $role_filter == "both"
          or .role == $role_filter
          or (.role == "tool" and $role_filter == "assistant")
        )
      | select(.turn >= $resolved_from and .turn <= $resolved_to)
      | if .role == "user" then
          "## User\n\n" + .text + "\n"
        elif .role == "assistant" then
          "## Claude\n\n" + .text + "\n"
        else
          .text + "\n"
        end
    ' "$file"
}

_claude_copy_deliver() {
  local content="$1" output_file="$2"

  if [[ -n "$output_file" ]]; then
    if [[ "$output_file" == "-" ]]; then
      print -r -- "$content"
      return 0
    fi
    local output_dir="${output_file:h}"
    mkdir -p "$output_dir" 2>/dev/null || return 1
    print -rn -- "$content" > "$output_file"
    return $?
  fi

  if [[ "${CLAUDE_COPY_CLIPBOARD:-}" == "stdout" ]]; then
    print -r -- "$content"
    return 0
  fi

  if command -v pbcopy >/dev/null 2>&1; then
    print -rn -- "$content" | pbcopy
    return 0
  fi

  if command -v wl-copy >/dev/null 2>&1; then
    print -rn -- "$content" | wl-copy
    return 0
  fi

  if command -v xclip >/dev/null 2>&1; then
    print -rn -- "$content" | xclip -selection clipboard
    return 0
  fi

  if command -v xsel >/dev/null 2>&1; then
    print -rn -- "$content" | xsel --clipboard --input
    return 0
  fi

  print -u2 "claude-copy: no clipboard command found; printed to stdout"
  print -r -- "$content"
}

claude-copy() {
  emulate -L zsh
  local selector="index" selector_value="1"
  local role_filter="both"
  local from_turn="1" to_turn="999999"
  local list_projects=0
  local global_scope=0
  local use_cache=1
  local force_reindex=0
  local include_tools=0
  local output_file=""
  local arg

  while (( $# > 0 )); do
    arg="$1"
    case "$arg" in
      --help|-h)
        _claude_copy_usage
        return 0
        ;;
      --list)
        list_projects=1
        shift
        ;;
      --global)
        global_scope=1
        shift
        ;;
      --reindex)
        force_reindex=1
        shift
        ;;
      --no-cache)
        use_cache=0
        shift
        ;;
      --with-tools)
        include_tools=1
        shift
        ;;
      -o|--output)
        if (( $# < 2 )); then
          print -u2 "claude-copy: $arg requires a path"
          return 2
        fi
        output_file="$2"
        shift 2
        ;;
      --last)
        selector="index"
        selector_value="1"
        shift
        ;;
      --session)
        if (( $# < 2 )); then
          print -u2 "claude-copy: --session requires an id"
          return 2
        fi
        selector="id"
        selector_value="$2"
        shift 2
        ;;
      --user)
        if [[ "$role_filter" == "assistant" ]]; then
          print -u2 "claude-copy: --user and --assistant are mutually exclusive"
          return 2
        fi
        role_filter="user"
        shift
        ;;
      --assistant)
        if [[ "$role_filter" == "user" ]]; then
          print -u2 "claude-copy: --user and --assistant are mutually exclusive"
          return 2
        fi
        role_filter="assistant"
        shift
        ;;
      --turn)
        if (( $# < 2 )) || ! [[ "$2" =~ '^-?[0-9]+$' ]] || (( $2 == 0 )); then
          print -u2 "claude-copy: --turn requires a nonzero integer"
          return 2
        fi
        from_turn="$2"
        to_turn="$2"
        shift 2
        ;;
      --from)
        if (( $# < 2 )) || ! [[ "$2" == <-> ]] || (( $2 < 1 )); then
          print -u2 "claude-copy: --from requires a positive number"
          return 2
        fi
        from_turn="$2"
        shift 2
        ;;
      --to)
        if (( $# < 2 )) || ! [[ "$2" == <-> ]] || (( $2 < 1 )); then
          print -u2 "claude-copy: --to requires a positive number"
          return 2
        fi
        to_turn="$2"
        shift 2
        ;;
      <->)
        selector="index"
        selector_value="$arg"
        shift
        ;;
      *)
        print -u2 "claude-copy: unknown argument: $arg"
        _claude_copy_usage >&2
        return 2
        ;;
    esac
  done

  _claude_copy_require_jq || return $?

  local scope_cwd="$PWD"
  (( global_scope )) && scope_cwd=""

  if (( list_projects )); then
    _claude_copy_list_projects "$scope_cwd" "$use_cache" "$force_reindex"
    return 0
  fi

  if (( from_turn > to_turn )); then
    print -u2 "claude-copy: --from must be <= --to"
    return 2
  fi

  local file id content
  if [[ "$selector" == "id" ]]; then
    file="$(_claude_copy_resolve_session_by_id "$selector_value" "$scope_cwd" "$use_cache" "$force_reindex")" || return $?
  else
    file="$(_claude_copy_resolve_session_by_index "$selector_value" "$scope_cwd" "$use_cache" "$force_reindex")" || return $?
  fi

  content="$(_claude_copy_render_session "$file" "$role_filter" "$from_turn" "$to_turn" "$include_tools")"
  if [[ -z "$content" ]]; then
    print -u2 "claude-copy: no matching messages found"
    return 1
  fi

  _claude_copy_deliver "$content" "$output_file"
}
