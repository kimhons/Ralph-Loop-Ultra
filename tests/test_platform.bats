#!/usr/bin/env bats
# Test suite for lib/core/platform.sh

load test_helper

setup() {
  create_test_dir
  load_module "platform.sh"
}

teardown() {
  cleanup_test_dir
}

# ============================================================================
# ru_platform_sed_i tests
# ============================================================================

@test "ru_platform_sed_i modifies file in place" {
  echo "hello world" > "$TEST_DIR/test.txt"
  ru_platform_sed_i 's/world/universe/' "$TEST_DIR/test.txt"

  run cat "$TEST_DIR/test.txt"
  [ "$status" -eq 0 ]
  [ "$output" = "hello universe" ]
}

@test "ru_platform_sed_i handles multiple substitutions" {
  echo -e "line1\nline2\nline3" > "$TEST_DIR/test.txt"
  ru_platform_sed_i 's/line/row/g' "$TEST_DIR/test.txt"

  run cat "$TEST_DIR/test.txt"
  [ "$status" -eq 0 ]
  [[ "$output" == *"row1"* ]]
  [[ "$output" == *"row2"* ]]
  [[ "$output" == *"row3"* ]]
}

# ============================================================================
# ru_platform_md5 tests
# ============================================================================

@test "ru_platform_md5 produces consistent hash for same content" {
  echo "test content" > "$TEST_DIR/file1.txt"
  hash1=$(ru_platform_md5 "$TEST_DIR/file1.txt")
  hash2=$(ru_platform_md5 "$TEST_DIR/file1.txt")

  [ "$hash1" = "$hash2" ]
  [ -n "$hash1" ]
  [ ${#hash1} -eq 32 ]  # MD5 hash is 32 hex chars
}

@test "ru_platform_md5 produces different hashes for different content" {
  echo "content A" > "$TEST_DIR/fileA.txt"
  echo "content B" > "$TEST_DIR/fileB.txt"

  hashA=$(ru_platform_md5 "$TEST_DIR/fileA.txt")
  hashB=$(ru_platform_md5 "$TEST_DIR/fileB.txt")

  [ "$hashA" != "$hashB" ]
}

@test "ru_platform_md5_string produces hash of string" {
  hash1=$(ru_platform_md5_string "hello world")
  hash2=$(ru_platform_md5_string "hello world")
  hash3=$(ru_platform_md5_string "different")

  [ "$hash1" = "$hash2" ]
  [ "$hash1" != "$hash3" ]
  [ ${#hash1} -eq 32 ]
}

# ============================================================================
# Timestamp tests
# ============================================================================

@test "ru_platform_timestamp returns epoch seconds" {
  timestamp=$(ru_platform_timestamp)

  # Should be numeric
  [[ "$timestamp" =~ ^[0-9]+$ ]]

  # Should be reasonable (after 2020-01-01 and before 2030-01-01)
  [ "$timestamp" -gt 1577836800 ]
  [ "$timestamp" -lt 1893456000 ]
}

@test "ru_platform_timestamp_ms returns milliseconds" {
  timestamp_ms=$(ru_platform_timestamp_ms)

  # Should be numeric
  [[ "$timestamp_ms" =~ ^[0-9]+$ ]]

  # Should be at least 13 digits (milliseconds since epoch)
  [ ${#timestamp_ms} -ge 13 ]
}

@test "ru_platform_timestamp_ns returns nanoseconds" {
  timestamp_ns=$(ru_platform_timestamp_ns)

  # Should be numeric
  [[ "$timestamp_ns" =~ ^[0-9]+$ ]]

  # Should be at least 19 digits (nanoseconds since epoch)
  [ ${#timestamp_ns} -ge 19 ]
}

@test "ru_platform_iso8601_timestamp returns ISO 8601 format" {
  iso_timestamp=$(ru_platform_iso8601_timestamp)

  # Should match ISO 8601 format: YYYY-MM-DDTHH:MM:SSZ
  [[ "$iso_timestamp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]
}

@test "ru_platform_mtime returns file modification time" {
  touch "$TEST_DIR/test.txt"
  sleep 1
  mtime=$(ru_platform_mtime "$TEST_DIR/test.txt")

  # Should be numeric and recent
  [[ "$mtime" =~ ^[0-9]+$ ]]
  [ "$mtime" -gt 1577836800 ]
}

# ============================================================================
# Project type detection tests
# ============================================================================

@test "ru_detect_project_type detects node project" {
  echo '{"name":"test"}' > "$TEST_DIR/package.json"

  run ru_detect_project_type "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "node" ]
}

@test "ru_detect_project_type detects python project" {
  touch "$TEST_DIR/requirements.txt"

  run ru_detect_project_type "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "python" ]
}

@test "ru_detect_project_type detects rust project" {
  echo '[package]' > "$TEST_DIR/Cargo.toml"

  run ru_detect_project_type "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "rust" ]
}

@test "ru_detect_project_type detects go project" {
  echo 'module example.com/test' > "$TEST_DIR/go.mod"

  run ru_detect_project_type "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "go" ]
}

@test "ru_detect_project_type detects flutter project" {
  mkdir -p "$TEST_DIR/lib"
  echo 'name: test' > "$TEST_DIR/pubspec.yaml"

  run ru_detect_project_type "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "flutter" ]
}

@test "ru_detect_project_type returns unknown for empty directory" {
  run ru_detect_project_type "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "unknown" ]
}

# ============================================================================
# Node package manager detection tests
# ============================================================================

@test "ru_detect_node_pm detects pnpm" {
  touch "$TEST_DIR/pnpm-lock.yaml"

  run ru_detect_node_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "pnpm" ]
}

@test "ru_detect_node_pm detects yarn" {
  touch "$TEST_DIR/yarn.lock"

  run ru_detect_node_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "yarn" ]
}

@test "ru_detect_node_pm detects bun" {
  touch "$TEST_DIR/bun.lockb"

  run ru_detect_node_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "bun" ]
}

@test "ru_detect_node_pm defaults to npm" {
  run ru_detect_node_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "npm" ]
}

# ============================================================================
# Python package manager detection tests
# ============================================================================

@test "ru_detect_python_pm detects poetry" {
  touch "$TEST_DIR/poetry.lock"

  run ru_detect_python_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "poetry" ]
}

@test "ru_detect_python_pm detects pdm" {
  touch "$TEST_DIR/pdm.lock"

  run ru_detect_python_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "pdm" ]
}

@test "ru_detect_python_pm detects uv" {
  touch "$TEST_DIR/uv.lock"

  run ru_detect_python_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "uv" ]
}

@test "ru_detect_python_pm defaults to pip" {
  run ru_detect_python_pm "$TEST_DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "pip" ]
}

# ============================================================================
# File operations tests
# ============================================================================

@test "ru_platform_find_code finds typescript files and excludes node_modules" {
  mkdir -p "$TEST_DIR/src"
  mkdir -p "$TEST_DIR/node_modules/lib"
  touch "$TEST_DIR/src/index.ts"
  touch "$TEST_DIR/src/utils.ts"
  touch "$TEST_DIR/node_modules/lib/vendor.ts"

  run ru_platform_find_code "$TEST_DIR" "ts"
  [ "$status" -eq 0 ]
  [[ "$output" == *"src/index.ts"* ]]
  [[ "$output" == *"src/utils.ts"* ]]
  [[ "$output" != *"node_modules"* ]]
}

@test "ru_platform_file_size returns correct byte count" {
  echo -n "12345" > "$TEST_DIR/test.txt"  # 5 bytes

  size=$(ru_platform_file_size "$TEST_DIR/test.txt")
  [ "$size" -eq 5 ]
}

@test "ru_platform_realpath resolves relative paths" {
  mkdir -p "$TEST_DIR/subdir"
  touch "$TEST_DIR/subdir/file.txt"

  cd "$TEST_DIR"
  realpath=$(ru_platform_realpath "subdir/file.txt")

  # Should be absolute path
  [[ "$realpath" == /* ]]
  [[ "$realpath" == *"/subdir/file.txt" ]]
}

@test "ru_platform_realpath resolves symlinks" {
  mkdir -p "$TEST_DIR/target"
  touch "$TEST_DIR/target/real.txt"
  ln -s "$TEST_DIR/target/real.txt" "$TEST_DIR/link.txt"

  realpath=$(ru_platform_realpath "$TEST_DIR/link.txt")

  [[ "$realpath" == *"/target/real.txt" ]]
}

@test "ru_platform_mktemp creates temporary file" {
  tempfile=$(ru_platform_mktemp ".txt")

  [ -f "$tempfile" ]
  [[ "$tempfile" == *".txt" ]]

  # Cleanup
  rm -f "$tempfile"
}

@test "ru_platform_mkdir creates directories recursively" {
  ru_platform_mkdir "$TEST_DIR/a/b/c"

  [ -d "$TEST_DIR/a" ]
  [ -d "$TEST_DIR/a/b" ]
  [ -d "$TEST_DIR/a/b/c" ]
}

@test "ru_platform_delete_file removes files" {
  touch "$TEST_DIR/file1.txt"
  touch "$TEST_DIR/file2.txt"

  ru_platform_delete_file "$TEST_DIR/file1.txt" "$TEST_DIR/file2.txt"

  [ ! -f "$TEST_DIR/file1.txt" ]
  [ ! -f "$TEST_DIR/file2.txt" ]
}

# ============================================================================
# Command detection tests
# ============================================================================

@test "ru_platform_has_command detects existing commands" {
  run ru_platform_has_command "sh"
  [ "$status" -eq 0 ]

  run ru_platform_has_command "ls"
  [ "$status" -eq 0 ]
}

@test "ru_platform_has_command returns 1 for nonexistent commands" {
  run ru_platform_has_command "nonexistent_tool_xyz_12345"
  [ "$status" -eq 1 ]
}

# ============================================================================
# Platform detection tests
# ============================================================================

@test "ru_platform_is_macos returns correctly based on OS" {
  run ru_platform_is_macos

  if [[ "$(uname -s)" == "Darwin" ]]; then
    [ "$status" -eq 0 ]
  else
    [ "$status" -eq 1 ]
  fi
}

# ============================================================================
# PCRE grep tests
# ============================================================================

@test "ru_platform_grep_p finds patterns in files" {
  echo -e "test123\nfoo456\nbar789" > "$TEST_DIR/test.txt"

  run ru_platform_grep_p '[0-9]+' "$TEST_DIR/test.txt"
  [ "$status" -eq 0 ]
  [[ "$output" == *"123"* ]]
  [[ "$output" == *"456"* ]]
  [[ "$output" == *"789"* ]]
}
