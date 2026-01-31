#!/usr/bin/env bash
# Ralph Ultra - Cross-Platform Abstraction Layer
# Provides portable alternatives for OS-specific commands
# macOS (Darwin) is the primary target; Linux is secondary
#
# Usage: source this file, then use ru_platform_* and ru_detect_* functions
# All functions are prefixed to avoid namespace pollution

set -euo pipefail

# Detect OS once at source time
RALPH_ULTRA_OS="$(uname -s)"
export RALPH_ULTRA_OS

# Portable sed in-place edit
# macOS BSD sed requires -i '' while GNU sed uses -i
# Usage: ru_platform_sed_i 's/old/new/g' file.txt
ru_platform_sed_i() {
    local expr="$1"
    local file="$2"

    if [[ ! -f "$file" ]]; then
        echo "Error: File not found: $file" >&2
        return 1
    fi

    case "$RALPH_ULTRA_OS" in
        Darwin)
            sed -i '' "$expr" "$file"
            ;;
        Linux)
            sed -i "$expr" "$file"
            ;;
        *)
            # Fallback for other systems
            local tmp
            tmp="$(mktemp)"
            sed "$expr" "$file" > "$tmp" && mv "$tmp" "$file"
            ;;
    esac
}

# Portable MD5 hash
# macOS has md5, Linux has md5sum, fallback to shasum
# Usage: ru_platform_md5 file.txt
# Outputs: hash string to stdout
ru_platform_md5() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        echo "Error: File not found: $file" >&2
        return 1
    fi

    if command -v md5sum &>/dev/null; then
        md5sum "$file" | awk '{print $1}'
    elif command -v md5 &>/dev/null; then
        md5 -q "$file"
    elif command -v shasum &>/dev/null; then
        shasum -a 256 "$file" | awk '{print $1}'
    else
        echo "Error: No MD5 utility found (tried md5sum, md5, shasum)" >&2
        return 1
    fi
}

# Portable grep with Perl regex equivalent
# macOS grep doesn't support -oP, use perl or grep -oE fallback
# Usage: ru_platform_grep_p pattern file1 file2 ...
ru_platform_grep_p() {
    if [[ $# -lt 1 ]]; then
        echo "Error: ru_platform_grep_p requires at least a pattern" >&2
        return 1
    fi

    local pattern="$1"
    shift

    # Try perl first (most compatible with PCRE)
    if command -v perl &>/dev/null; then
        perl -nle "print \$& while m{$pattern}g" "$@"
    elif grep -P '' /dev/null 2>/dev/null; then
        # GNU grep with -P support
        grep -oP "$pattern" "$@"
    else
        # Fallback to extended regex (not as powerful but works)
        grep -oE "$pattern" "$@"
    fi
}

# Portable nanosecond timestamp
# macOS date doesn't support %N
# Outputs: nanosecond timestamp to stdout
ru_platform_timestamp_ns() {
    case "$RALPH_ULTRA_OS" in
        Darwin)
            # macOS: use gdate if available, otherwise perl
            if command -v gdate &>/dev/null; then
                gdate +%s%N
            elif command -v perl &>/dev/null; then
                perl -MTime::HiRes=time -e 'printf "%.0f\n", time()*1_000_000_000'
            else
                # Fallback: microseconds padded with zeros
                python3 -c 'import time; print(int(time.time() * 1_000_000_000))' 2>/dev/null || echo "$(date +%s)000000000"
            fi
            ;;
        Linux)
            date +%s%N
            ;;
        *)
            # Fallback for other systems
            echo "$(date +%s)000000000"
            ;;
    esac
}

# Portable epoch seconds (always works)
# Outputs: epoch timestamp in seconds
ru_platform_timestamp() {
    date +%s
}

# Portable ISO 8601 UTC timestamp
# Outputs: timestamp like 2026-01-31T12:00:00Z
ru_platform_iso8601_timestamp() {
    date -u '+%Y-%m-%dT%H:%M:%SZ'
}

# Portable file modification time
# macOS stat uses -f '%m', Linux uses -c '%Y'
# Usage: ru_platform_mtime file.txt
# Outputs: mtime as epoch seconds
ru_platform_mtime() {
    local file="$1"

    if [[ ! -e "$file" ]]; then
        echo "Error: File not found: $file" >&2
        return 1
    fi

    case "$RALPH_ULTRA_OS" in
        Darwin)
            stat -f '%m' "$file"
            ;;
        Linux)
            stat -c '%Y' "$file"
            ;;
        *)
            # Fallback using ls (less precise but portable)
            perl -e 'print((stat($ARGV[0]))[9])' "$file" 2>/dev/null || echo "0"
            ;;
    esac
}

# Portable realpath (readlink -f doesn't work on macOS)
# Usage: ru_platform_realpath some/relative/path
# Outputs: absolute resolved path
ru_platform_realpath() {
    local path="$1"

    # Try realpath command first (most reliable)
    if command -v realpath &>/dev/null; then
        realpath "$path"
        return
    fi

    # Try readlink -f (works on Linux, not macOS)
    if readlink -f "$path" 2>/dev/null; then
        return
    fi

    # Fallback for macOS and other systems
    if [[ -d "$path" ]]; then
        (cd "$path" && pwd)
    elif [[ -f "$path" ]]; then
        local dir
        local file
        dir="$(dirname "$path")"
        file="$(basename "$path")"
        echo "$(cd "$dir" && pwd)/$file"
    else
        # Path doesn't exist, resolve as much as possible
        local dir
        local file
        dir="$(dirname "$path")"
        file="$(basename "$path")"
        if [[ -d "$dir" ]]; then
            echo "$(cd "$dir" && pwd)/$file"
        else
            # Can't resolve, return as-is with warning
            echo "Warning: Cannot resolve path: $path" >&2
            echo "$path"
        fi
    fi
}

# Portable mktemp that works on both platforms
# Usage: ru_platform_mktemp [suffix]
# Outputs: path to created temp file
ru_platform_mktemp() {
    local suffix="${1:-}"
    mktemp "${TMPDIR:-/tmp}/ralph-ultra.XXXXXX${suffix:+.$suffix}"
}

# Check if a command exists
# Usage: ru_platform_has_command jq
# Returns: 0 if exists, 1 if not
ru_platform_has_command() {
    command -v "$1" &>/dev/null
}

# Detect project type from filesystem
# Usage: ru_detect_project_type [directory]
# Outputs: node|python|rust|go|flutter|unknown
ru_detect_project_type() {
    local dir="${1:-.}"

    if [[ ! -d "$dir" ]]; then
        echo "unknown"
        return
    fi

    # Check in order of specificity
    if [[ -f "${dir}/package.json" ]]; then
        echo "node"
    elif [[ -f "${dir}/pyproject.toml" ]] || [[ -f "${dir}/setup.py" ]] || [[ -f "${dir}/requirements.txt" ]]; then
        echo "python"
    elif [[ -f "${dir}/Cargo.toml" ]]; then
        echo "rust"
    elif [[ -f "${dir}/go.mod" ]]; then
        echo "go"
    elif [[ -f "${dir}/pubspec.yaml" ]]; then
        echo "flutter"
    else
        echo "unknown"
    fi
}

# Detect package manager for Node projects
# Usage: ru_detect_node_pm [directory]
# Outputs: pnpm|yarn|bun|npm
ru_detect_node_pm() {
    local dir="${1:-.}"

    if [[ ! -d "$dir" ]]; then
        echo "npm"
        return
    fi

    # Check lockfiles in order of preference
    if [[ -f "${dir}/pnpm-lock.yaml" ]]; then
        echo "pnpm"
    elif [[ -f "${dir}/yarn.lock" ]]; then
        echo "yarn"
    elif [[ -f "${dir}/bun.lockb" ]]; then
        echo "bun"
    else
        echo "npm"
    fi
}

# Detect package manager for Python projects
# Usage: ru_detect_python_pm [directory]
# Outputs: poetry|pdm|uv|pip
ru_detect_python_pm() {
    local dir="${1:-.}"

    if [[ ! -d "$dir" ]]; then
        echo "pip"
        return
    fi

    # Check lockfiles in order of preference
    if [[ -f "${dir}/poetry.lock" ]]; then
        echo "poetry"
    elif [[ -f "${dir}/pdm.lock" ]]; then
        echo "pdm"
    elif [[ -f "${dir}/uv.lock" ]]; then
        echo "uv"
    else
        echo "pip"
    fi
}

# Portable find with proper grouping (fixes BSD find issues)
# Always wrap OR conditions in \( \)
# Usage: ru_platform_find_code [directory] [type]
# Types: node|python|rust|go|flutter|all
# Outputs: list of matching files
ru_platform_find_code() {
    local dir="${1:-.}"
    local type="${2:-node}"

    if [[ ! -d "$dir" ]]; then
        echo "Error: Directory not found: $dir" >&2
        return 1
    fi

    case "$type" in
        node)
            find "$dir" \( -name "*.ts" -o -name "*.tsx" -o -name "*.js" -o -name "*.jsx" \) \
                -not -path '*/node_modules/*' \
                -not -path '*/.next/*' \
                -not -path '*/dist/*' \
                -not -path '*/build/*' \
                -type f
            ;;
        python)
            find "$dir" \( -name "*.py" \) \
                -not -path '*/__pycache__/*' \
                -not -path '*/.venv/*' \
                -not -path '*/venv/*' \
                -not -path '*/.pytest_cache/*' \
                -not -path '*/dist/*' \
                -type f
            ;;
        rust)
            find "$dir" \( -name "*.rs" \) \
                -not -path '*/target/*' \
                -type f
            ;;
        go)
            find "$dir" \( -name "*.go" \) \
                -not -path '*/vendor/*' \
                -type f
            ;;
        flutter)
            find "$dir" \( -name "*.dart" \) \
                -not -path '*/.dart_tool/*' \
                -not -path '*/build/*' \
                -type f
            ;;
        all|*)
            find "$dir" \( \
                -name "*.ts" -o -name "*.tsx" -o -name "*.js" -o -name "*.jsx" -o \
                -name "*.py" -o -name "*.go" -o -name "*.rs" -o -name "*.dart" \
                \) \
                -not -path '*/node_modules/*' \
                -not -path '*/__pycache__/*' \
                -not -path '*/target/*' \
                -not -path '*/vendor/*' \
                -not -path '*/.dart_tool/*' \
                -not -path '*/.next/*' \
                -not -path '*/dist/*' \
                -not -path '*/build/*' \
                -type f
            ;;
    esac
}

# Portable mkdir -p wrapper
ru_platform_mkdir() {
    mkdir -p "$@"
}

# Portable file deletion
ru_platform_delete_file() {
    rm -f "$@"
}

# Portable millisecond timestamp
ru_platform_timestamp_ms() {
    case "$RALPH_ULTRA_OS" in
        Darwin)
            if command -v gdate &>/dev/null; then
                gdate +%s%3N
            elif command -v perl &>/dev/null; then
                perl -MTime::HiRes=time -e 'printf "%.0f\n", time()*1000'
            elif command -v python3 &>/dev/null; then
                python3 -c 'import time; print(int(time.time() * 1000))'
            else
                echo "$(($(date +%s) * 1000))"
            fi
            ;;
        Linux)
            date +%s%3N
            ;;
        *)
            echo "$(($(date +%s) * 1000))"
            ;;
    esac
}

# Portable check for macOS
ru_platform_is_macos() {
    [[ "$RALPH_ULTRA_OS" == "Darwin" ]]
}

# Get file size in bytes (portable)
ru_platform_file_size() {
    local file="$1"
    if [[ ! -f "$file" ]]; then
        echo "0"
        return 1
    fi
    case "$RALPH_ULTRA_OS" in
        Darwin) stat -f '%z' "$file" ;;
        Linux)  stat -c '%s' "$file" ;;
        *)      wc -c < "$file" | tr -d ' ' ;;
    esac
}

# Portable MD5 of a string (not file)
ru_platform_md5_string() {
    local input="$1"
    if command -v md5sum &>/dev/null; then
        echo -n "$input" | md5sum | awk '{print $1}'
    elif command -v md5 &>/dev/null; then
        echo -n "$input" | md5
    elif command -v shasum &>/dev/null; then
        echo -n "$input" | shasum -a 256 | awk '{print $1}'
    else
        echo "no-hash"
    fi
}

# Export all functions for subshells
export -f ru_platform_sed_i
export -f ru_platform_md5
export -f ru_platform_grep_p
export -f ru_platform_timestamp_ns
export -f ru_platform_timestamp
export -f ru_platform_iso8601_timestamp
export -f ru_platform_mtime
export -f ru_platform_realpath
export -f ru_platform_mktemp
export -f ru_platform_has_command
export -f ru_detect_project_type
export -f ru_detect_node_pm
export -f ru_detect_python_pm
export -f ru_platform_find_code
export -f ru_platform_mkdir
export -f ru_platform_delete_file
export -f ru_platform_timestamp_ms
export -f ru_platform_is_macos
export -f ru_platform_file_size
export -f ru_platform_md5_string
