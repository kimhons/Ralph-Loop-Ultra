#!/usr/bin/env bash
set -euo pipefail

# deep-codebase-navigator.sh
# Builds a navigable index of the codebase using regex-based parsing

skill_name() {
  echo "deep-codebase-navigator"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")
  command -v grep >/dev/null 2>&1 || missing+=("grep")

  if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing dependencies: ${missing[*]}"
    return 1
  fi

  return 0
}

# Extract TypeScript/JavaScript symbols
_extract_ts_symbols() {
  local file="$1"
  local symbols=()

  # Extract exports
  while IFS= read -r line; do
    local name
    # export function name(
    if echo "$line" | grep -qE '^export (async )?function [a-zA-Z_][a-zA-Z0-9_]*'; then
      name=$(echo "$line" | sed -E 's/^export (async )?function ([a-zA-Z_][a-zA-Z0-9_]*).*/\2/')
      [ -n "$name" ] && symbols+=("function:$name")
    fi

    # export class Name
    if echo "$line" | grep -qE '^export (abstract )?class [a-zA-Z_][a-zA-Z0-9_]*'; then
      name=$(echo "$line" | sed -E 's/^export (abstract )?class ([a-zA-Z_][a-zA-Z0-9_]*).*/\2/')
      [ -n "$name" ] && symbols+=("class:$name")
    fi

    # export interface Name
    if echo "$line" | grep -qE '^export interface [a-zA-Z_][a-zA-Z0-9_]*'; then
      name=$(echo "$line" | sed -E 's/^export interface ([a-zA-Z_][a-zA-Z0-9_]*).*/\1/')
      [ -n "$name" ] && symbols+=("interface:$name")
    fi

    # export type Name
    if echo "$line" | grep -qE '^export type [a-zA-Z_][a-zA-Z0-9_]*'; then
      name=$(echo "$line" | sed -E 's/^export type ([a-zA-Z_][a-zA-Z0-9_]*).*/\1/')
      [ -n "$name" ] && symbols+=("type:$name")
    fi

    # export const name =
    if echo "$line" | grep -qE '^export const [a-zA-Z_][a-zA-Z0-9_]* ='; then
      name=$(echo "$line" | sed -E 's/^export const ([a-zA-Z_][a-zA-Z0-9_]*) =.*/\1/')
      [ -n "$name" ] && symbols+=("const:$name")
    fi
  done < "$file"

  printf '%s\n' "${symbols[@]}"
}

# Extract Python symbols
_extract_py_symbols() {
  local file="$1"
  local symbols=()
  local line_num=0

  while IFS= read -r line; do
    line_num=$((line_num + 1))

    # class ClassName:
    if echo "$line" | grep -qE '^class [a-zA-Z_][a-zA-Z0-9_]*'; then
      local name
      name=$(echo "$line" | sed -E 's/^class ([a-zA-Z_][a-zA-Z0-9_]*).*/\1/')
      [ -n "$name" ] && symbols+=("class:$name:$line_num")
    fi

    # def function_name(
    if echo "$line" | grep -qE '^(async )?def [a-zA-Z_][a-zA-Z0-9_]*'; then
      local name
      name=$(echo "$line" | sed -E 's/^(async )?def ([a-zA-Z_][a-zA-Z0-9_]*).*/\2/')
      [ -n "$name" ] && symbols+=("function:$name:$line_num")
    fi

    # @decorator
    if echo "$line" | grep -qE '^@[a-zA-Z_][a-zA-Z0-9_]*'; then
      local name
      name=$(echo "$line" | sed -E 's/^@([a-zA-Z_][a-zA-Z0-9_]*).*/\1/')
      [ -n "$name" ] && symbols+=("decorator:$name:$line_num")
    fi
  done < "$file"

  printf '%s\n' "${symbols[@]}"
}

# Extract Go symbols
_extract_go_symbols() {
  local file="$1"
  local symbols=()
  local line_num=0

  while IFS= read -r line; do
    line_num=$((line_num + 1))

    # type Name struct {
    if echo "$line" | grep -qE '^type [A-Z][a-zA-Z0-9]* struct'; then
      local name
      name=$(echo "$line" | sed -E 's/^type ([A-Z][a-zA-Z0-9]*) struct.*/\1/')
      [ -n "$name" ] && symbols+=("struct:$name:$line_num")
    fi

    # type Name interface {
    if echo "$line" | grep -qE '^type [A-Z][a-zA-Z0-9]* interface'; then
      local name
      name=$(echo "$line" | sed -E 's/^type ([A-Z][a-zA-Z0-9]*) interface.*/\1/')
      [ -n "$name" ] && symbols+=("interface:$name:$line_num")
    fi

    # func Name(
    if echo "$line" | grep -qE '^func [A-Z][a-zA-Z0-9]*\('; then
      local name
      name=$(echo "$line" | sed -E 's/^func ([A-Z][a-zA-Z0-9]*)\(.*/\1/')
      [ -n "$name" ] && symbols+=("function:$name:$line_num")
    fi

    # func (r *Receiver) Method(
    if echo "$line" | grep -qE '^func \([^)]+\) [A-Z][a-zA-Z0-9]*\('; then
      local name
      name=$(echo "$line" | sed -E 's/^func \([^)]+\) ([A-Z][a-zA-Z0-9]*)\(.*/\1/')
      [ -n "$name" ] && symbols+=("method:$name:$line_num")
    fi
  done < "$file"

  printf '%s\n' "${symbols[@]}"
}

# Extract Rust symbols
_extract_rs_symbols() {
  local file="$1"
  local symbols=()
  local line_num=0

  while IFS= read -r line; do
    line_num=$((line_num + 1))

    # pub struct Name
    if echo "$line" | grep -qE '^pub struct [A-Z][a-zA-Z0-9]*'; then
      local name
      name=$(echo "$line" | sed -E 's/^pub struct ([A-Z][a-zA-Z0-9]*).*/\1/')
      [ -n "$name" ] && symbols+=("struct:$name:$line_num")
    fi

    # pub trait Name
    if echo "$line" | grep -qE '^pub trait [A-Z][a-zA-Z0-9]*'; then
      local name
      name=$(echo "$line" | sed -E 's/^pub trait ([A-Z][a-zA-Z0-9]*).*/\1/')
      [ -n "$name" ] && symbols+=("trait:$name:$line_num")
    fi

    # pub fn name(
    if echo "$line" | grep -qE '^pub (async )?fn [a-z_][a-zA-Z0-9_]*'; then
      local name
      name=$(echo "$line" | sed -E 's/^pub (async )?fn ([a-z_][a-zA-Z0-9_]*).*/\2/')
      [ -n "$name" ] && symbols+=("function:$name:$line_num")
    fi

    # impl Name
    if echo "$line" | grep -qE '^impl [A-Z][a-zA-Z0-9]*'; then
      local name
      name=$(echo "$line" | sed -E 's/^impl ([A-Z][a-zA-Z0-9]*).*/\1/')
      [ -n "$name" ] && symbols+=("impl:$name:$line_num")
    fi
  done < "$file"

  printf '%s\n' "${symbols[@]}"
}

# Extract imports from a file
_extract_imports() {
  local file="$1"
  local ext="${file##*.}"
  local imports=()

  case "$ext" in
    ts|tsx|js|jsx)
      # import { X } from 'module'
      # import X from 'module'
      while IFS= read -r line; do
        if echo "$line" | grep -qE '^import .* from ['\''"]'; then
          local module
          module=$(echo "$line" | sed -E "s/.*from ['\"](.*)['\"].*/\1/")
          [ -n "$module" ] && imports+=("$module")
        fi
      done < "$file"
      ;;

    py)
      # import module
      # from module import X
      while IFS= read -r line; do
        if echo "$line" | grep -qE '^import [a-zA-Z_]'; then
          local module
          module=$(echo "$line" | sed -E 's/^import ([a-zA-Z_][a-zA-Z0-9_]*).*/\1/')
          [ -n "$module" ] && imports+=("$module")
        fi

        if echo "$line" | grep -qE '^from [a-zA-Z_].* import'; then
          local module
          module=$(echo "$line" | sed -E 's/^from ([a-zA-Z_][a-zA-Z0-9_.]*) import.*/\1/')
          [ -n "$module" ] && imports+=("$module")
        fi
      done < "$file"
      ;;

    go)
      # import "package"
      # import ( "pkg1" "pkg2" )
      local in_import_block=false
      while IFS= read -r line; do
        if echo "$line" | grep -qE '^import \('; then
          in_import_block=true
          continue
        fi

        if [ "$in_import_block" = true ]; then
          if echo "$line" | grep -qE '^\)'; then
            in_import_block=false
            continue
          fi

          local pkg
          pkg=$(echo "$line" | sed -E 's/.*"([^"]+)".*/\1/')
          [ -n "$pkg" ] && imports+=("$pkg")
        fi

        if echo "$line" | grep -qE '^import "[^"]+"'; then
          local pkg
          pkg=$(echo "$line" | sed -E 's/^import "([^"]+)".*/\1/')
          [ -n "$pkg" ] && imports+=("$pkg")
        fi
      done < "$file"
      ;;

    rs)
      # use std::collections::HashMap;
      while IFS= read -r line; do
        if echo "$line" | grep -qE '^use [a-z_]'; then
          local module
          module=$(echo "$line" | sed -E 's/^use ([^;]+).*/\1/')
          [ -n "$module" ] && imports+=("$module")
        fi
      done < "$file"
      ;;
  esac

  printf '%s\n' "${imports[@]}"
}

# Infer directory purpose
_infer_directory_purpose() {
  local dir="$1"
  local basename
  basename=$(basename "$dir")

  case "$basename" in
    src|lib) echo "source code" ;;
    test|tests|__tests__|spec) echo "tests" ;;
    docs|documentation) echo "documentation" ;;
    scripts|bin) echo "scripts/tools" ;;
    config|.config) echo "configuration" ;;
    build|dist|out|target) echo "build output" ;;
    node_modules|vendor|packages) echo "dependencies" ;;
    components) echo "UI components" ;;
    utils|helpers|common) echo "utilities" ;;
    api|server) echo "backend API" ;;
    models|entities|schemas) echo "data models" ;;
    services) echo "business logic" ;;
    *) echo "general" ;;
  esac
}

# Build incremental index
_build_index() {
  local project_dir="$1"
  local cache_dir="$project_dir/.ralph-ultra/cache"
  mkdir -p "$cache_dir"

  local index_file="$cache_dir/codebase-index.json"
  local existing_index="{}"

  # Load existing index if available
  if [ -f "$index_file" ]; then
    existing_index=$(cat "$index_file")
    ru_log_info "Found existing index, performing incremental update"
  fi

  # Find all code files
  local code_files
  code_files=$(ru_platform_find_code "$project_dir" 2>/dev/null || echo "")

  local all_symbols="[]"
  local all_imports="{}"
  local file_list="[]"
  local languages="{}"
  local total_lines=0
  local files_indexed=0

  while IFS= read -r file; do
    [ -z "$file" ] || [ ! -f "$file" ] && continue

    local relative_file="${file#$project_dir/}"
    local ext="${file##*.}"

    # Get file modification time
    local current_mtime
    current_mtime=$(ru_platform_mtime "$file")

    # Check if file needs reindexing
    local cached_mtime
    cached_mtime=$(echo "$existing_index" | jq -r --arg f "$relative_file" '.files[] | select(.path == $f) | .mtime // 0' 2>/dev/null || echo "0")

    # Skip if file hasn't changed
    if [ "$current_mtime" = "$cached_mtime" ] && [ "$cached_mtime" != "0" ]; then
      ru_log_info "Skipping unchanged file: $relative_file"
      # Copy cached data
      local cached_file_data
      cached_file_data=$(echo "$existing_index" | jq -c --arg f "$relative_file" '.files[] | select(.path == $f)' 2>/dev/null || echo "")
      if [ -n "$cached_file_data" ]; then
        file_list=$(echo "$file_list" | jq --argjson fd "$cached_file_data" '. += [$fd]')
      fi
      continue
    fi

    files_indexed=$((files_indexed + 1))

    # Count lines
    local line_count
    line_count=$(wc -l < "$file" 2>/dev/null | tr -d ' ')
    total_lines=$((total_lines + line_count))

    # Track language
    local lang_count
    lang_count=$(echo "$languages" | jq -r --arg ext "$ext" '.[$ext] // 0')
    lang_count=$((lang_count + 1))
    languages=$(echo "$languages" | jq --arg ext "$ext" --arg count "$lang_count" '.[$ext] = ($count | tonumber)')

    # Extract symbols based on file type
    local symbols=()
    case "$ext" in
      ts|tsx|js|jsx)
        while IFS= read -r line; do
          symbols+=("$line")
        done < <(_extract_ts_symbols "$file")
        ;;
      py)
        while IFS= read -r line; do
          symbols+=("$line")
        done < <(_extract_py_symbols "$file")
        ;;
      go)
        while IFS= read -r line; do
          symbols+=("$line")
        done < <(_extract_go_symbols "$file")
        ;;
      rs)
        while IFS= read -r line; do
          symbols+=("$line")
        done < <(_extract_rs_symbols "$file")
        ;;
    esac

    # Add symbols to index
    for symbol in "${symbols[@]}"; do
      [ -z "$symbol" ] && continue

      IFS=: read -r type name line_num <<< "$symbol"
      [ -z "$line_num" ] && line_num="0"

      local symbol_obj
      symbol_obj=$(ru_json_create \
        name "$name" \
        type "$type" \
        file "$relative_file" \
        line "$line_num")

      all_symbols=$(echo "$all_symbols" | jq --argjson s "$symbol_obj" '. += [$s]')
    done

    # Extract imports
    local imports=()
    while IFS= read -r line; do
      imports+=("$line")
    done < <(_extract_imports "$file")

    if [ ${#imports[@]} -gt 0 ]; then
      local imports_json="[]"
      for imp in "${imports[@]}"; do
        [ -z "$imp" ] && continue
        imports_json=$(echo "$imports_json" | jq --arg i "$imp" '. += [$i]')
      done

      all_imports=$(echo "$all_imports" | jq --arg f "$relative_file" --argjson imps "$imports_json" '.[$f] = $imps')
    fi

    # Add file to list
    local file_obj
    file_obj=$(ru_json_create \
      path "$relative_file" \
      lines "$line_count" \
      language "$ext" \
      mtime "$current_mtime")

    file_list=$(echo "$file_list" | jq --argjson fo "$file_obj" '. += [$fo]')

  done <<< "$code_files"

  ru_log_info "Indexed $files_indexed files"

  echo "$all_symbols"
  echo "$all_imports"
  echo "$file_list"
  echo "$languages"
  echo "$total_lines"
}

skill_run() {
  local project_dir="${1:-$(pwd)}"
  local config_json_path="${2:-}"

  ru_log_info "Building codebase index for: $project_dir"

  # Build index
  local index_result
  index_result=$(_build_index "$project_dir")

  local all_symbols
  all_symbols=$(echo "$index_result" | sed -n '1p')
  local all_imports
  all_imports=$(echo "$index_result" | sed -n '2p')
  local file_list
  file_list=$(echo "$index_result" | sed -n '3p')
  local languages
  languages=$(echo "$index_result" | sed -n '4p')
  local total_lines
  total_lines=$(echo "$index_result" | sed -n '5p')

  local files_indexed
  files_indexed=$(echo "$file_list" | jq 'length')

  # Find largest files
  local largest_files
  largest_files=$(echo "$file_list" | jq '[.[] | {path: .path, lines: .lines}] | sort_by(.lines) | reverse | .[0:10]')

  # Build statistics
  local statistics
  statistics=$(jq -n \
    --arg total_lines "$total_lines" \
    --argjson langs "$languages" \
    --argjson largest "$largest_files" \
    '{
      total_lines: ($total_lines | tonumber),
      languages: $langs,
      largest_files: $largest
    }')

  # Build directory structure
  local dir_structure="[]"
  local dirs
  dirs=$(find "$project_dir" -type d -not -path '*/\.*' -not -path '*/node_modules/*' -not -path '*/venv/*' -not -path '*/target/*' 2>/dev/null | head -20 || echo "")

  while IFS= read -r dir; do
    [ -z "$dir" ] || [ ! -d "$dir" ] && continue

    local relative_dir="${dir#$project_dir/}"
    [ "$relative_dir" = "$project_dir" ] && relative_dir="."

    local purpose
    purpose=$(_infer_directory_purpose "$dir")

    local dir_obj
    dir_obj=$(ru_json_create \
      path "$relative_dir" \
      purpose "$purpose")

    dir_structure=$(echo "$dir_structure" | jq --argjson d "$dir_obj" '. += [$d]')
  done <<< "$dirs"

  # Save index to cache
  local cache_dir="$project_dir/.ralph-ultra/cache"
  mkdir -p "$cache_dir"
  local index_file="$cache_dir/codebase-index.json"

  local output
  output=$(jq -n \
    --arg root "$project_dir" \
    --argjson langs "$languages" \
    --arg files_indexed "$files_indexed" \
    --argjson symbols "$all_symbols" \
    --argjson imports "$all_imports" \
    --argjson files "$file_list" \
    --argjson dirs "$dir_structure" \
    --argjson stats "$statistics" \
    '{
      project_root: $root,
      languages: $langs,
      files_indexed: ($files_indexed | tonumber),
      symbols: $symbols,
      imports: $imports,
      files: $files,
      directory_structure: $dirs,
      statistics: $stats,
      last_indexed_at: (now | todate)
    }')

  echo "$output" > "$index_file"

  ru_log_info "Index saved to: $index_file"

  # Output to stdout
  echo "$output"
}

# If run directly (not sourced), execute skill_run
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  skill_run "$@"
fi
