#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Skill: schema-migration-governor
# Description: Validates and governs database schema migrations
# ============================================================================

skill_name() {
  echo "schema-migration-governor"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  if ! command -v jq &>/dev/null; then
    missing+=("jq")
  fi

  if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing dependencies: ${missing[*]}" >&2
    return 1
  fi

  return 0
}

# Detect ORM framework
detect_orm() {
  local project_dir="$1"

  # Prisma
  if [ -f "$project_dir/prisma/schema.prisma" ]; then
    echo "prisma"
    return 0
  fi

  # Alembic (SQLAlchemy)
  if [ -f "$project_dir/alembic.ini" ] && [ -d "$project_dir/alembic" ]; then
    echo "alembic"
    return 0
  fi

  # TypeORM
  if [ -f "$project_dir/ormconfig.json" ] || [ -f "$project_dir/ormconfig.js" ] || [ -f "$project_dir/data-source.ts" ]; then
    echo "typeorm"
    return 0
  fi

  # Drizzle
  if [ -f "$project_dir/drizzle.config.ts" ] || [ -f "$project_dir/drizzle.config.js" ]; then
    echo "drizzle"
    return 0
  fi

  # Django
  if [ -f "$project_dir/manage.py" ]; then
    if find "$project_dir" -name "models.py" -type f 2>/dev/null | grep -q "models.py"; then
      echo "django"
      return 0
    fi
  fi

  echo "unknown"
}

# Check Prisma migrations
check_prisma() {
  local project_dir="$1"

  ru_log_info "Checking Prisma migrations..."

  local migration_status="unknown"
  local pending_migrations="[]"
  local validation_errors="[]"

  # Check if npx is available
  if ! command -v npx &>/dev/null; then
    ru_log_warn "npx not found, skipping Prisma CLI checks"
    validation_errors=$(echo "[]" | jq '. + ["npx not available for Prisma CLI checks"]')
  else
    # Validate schema
    if npx prisma validate &>/dev/null; then
      ru_log_info "Prisma schema is valid"
      migration_status="valid"
    else
      ru_log_error "Prisma schema validation failed"
      validation_errors=$(echo "[]" | jq '. + ["Prisma schema validation failed"]')
      migration_status="invalid"
    fi

    # Check migration status
    local migrate_status_output
    migrate_status_output=$(npx prisma migrate status 2>&1 || echo "")

    if echo "$migrate_status_output" | grep -q "No pending migrations"; then
      migration_status="up_to_date"
    elif echo "$migrate_status_output" | grep -q "pending migration"; then
      migration_status="pending"

      # Extract pending migration names
      local pending_list
      pending_list=$(echo "$migrate_status_output" | grep "migration:" | sed 's/.*migration: //' || echo "")

      if [ -n "$pending_list" ]; then
        pending_migrations=$(echo "$pending_list" | jq -R . | jq -s .)
      fi
    fi
  fi

  # Check migration files for destructive operations
  local migrations_dir="$project_dir/prisma/migrations"
  local destructive_ops="[]"

  if [ -d "$migrations_dir" ]; then
    local migration_files
    migration_files=$(find "$migrations_dir" -name "*.sql" -type f 2>/dev/null || echo "")

    if [ -n "$migration_files" ]; then
      while IFS= read -r file; do
        if [ -f "$file" ]; then
          # Check for destructive SQL
          if grep -qiE "DROP TABLE|DROP COLUMN|TRUNCATE|DELETE FROM" "$file"; then
            local relative_path="${file#$project_dir/}"
            local operations
            operations=$(grep -iE "DROP TABLE|DROP COLUMN|TRUNCATE|DELETE FROM" "$file" | head -5)

            local ops_json
            ops_json=$(echo "$operations" | jq -R . | jq -s .)

            local destructive_entry
            destructive_entry=$(jq -n \
              --arg file "$relative_path" \
              --argjson operations "$ops_json" \
              '{
                "file": $file,
                "operations": $operations
              }')

            destructive_ops=$(echo "$destructive_ops" | jq --argjson entry "$destructive_entry" '. + [$entry]')
          fi
        fi
      done <<< "$migration_files"
    fi
  fi

  jq -n \
    --arg status "$migration_status" \
    --argjson pending "$pending_migrations" \
    --argjson destructive "$destructive_ops" \
    --argjson errors "$validation_errors" \
    '{
      "migration_status": $status,
      "pending_migrations": $pending,
      "destructive_operations": $destructive,
      "validation_errors": $errors
    }'
}

# Check Alembic migrations
check_alembic() {
  local project_dir="$1"

  ru_log_info "Checking Alembic migrations..."

  local migration_status="unknown"
  local pending_migrations="[]"
  local validation_errors="[]"
  local multiple_heads=false

  # Check if alembic command is available
  if ! command -v alembic &>/dev/null; then
    ru_log_warn "alembic not found, skipping CLI checks"
    validation_errors=$(echo "[]" | jq '. + ["alembic CLI not available"]')
  else
    # Check for multiple heads
    local heads_output
    heads_output=$(cd "$project_dir" && alembic heads 2>&1 || echo "")

    local head_count
    head_count=$(echo "$heads_output" | grep -c "^[a-f0-9]" || echo "0")

    if [ "$head_count" -gt 1 ]; then
      multiple_heads=true
      ru_log_warn "Multiple Alembic heads detected: $head_count"
      validation_errors=$(echo "$validation_errors" | jq '. + ["Multiple migration heads detected"]')
    fi

    # Check current revision
    local current_output
    current_output=$(cd "$project_dir" && alembic current 2>&1 || echo "")

    if echo "$current_output" | grep -q "None"; then
      migration_status="not_initialized"
    else
      migration_status="initialized"
    fi
  fi

  # Check migration files for destructive operations
  local migrations_dir="$project_dir/alembic/versions"
  local destructive_ops="[]"

  if [ -d "$migrations_dir" ]; then
    local migration_files
    migration_files=$(find "$migrations_dir" -name "*.py" -type f 2>/dev/null || echo "")

    if [ -n "$migration_files" ]; then
      while IFS= read -r file; do
        if [ -f "$file" ]; then
          # Check for destructive operations
          if grep -qE "drop_table|drop_column|execute.*DROP|execute.*TRUNCATE" "$file"; then
            local relative_path="${file#$project_dir/}"
            local operations
            operations=$(grep -E "drop_table|drop_column|execute.*DROP|execute.*TRUNCATE" "$file" | head -5)

            local ops_json
            ops_json=$(echo "$operations" | jq -R . | jq -s .)

            local destructive_entry
            destructive_entry=$(jq -n \
              --arg file "$relative_path" \
              --argjson operations "$ops_json" \
              '{
                "file": $file,
                "operations": $operations
              }')

            destructive_ops=$(echo "$destructive_ops" | jq --argjson entry "$destructive_entry" '. + [$entry]')
          fi
        fi
      done <<< "$migration_files"
    fi
  fi

  jq -n \
    --arg status "$migration_status" \
    --argjson pending "$pending_migrations" \
    --argjson destructive "$destructive_ops" \
    --argjson errors "$validation_errors" \
    --argjson multiple_heads "$multiple_heads" \
    '{
      "migration_status": $status,
      "pending_migrations": $pending,
      "destructive_operations": $destructive,
      "validation_errors": $errors,
      "multiple_heads": $multiple_heads
    }'
}

# Check TypeORM migrations
check_typeorm() {
  local project_dir="$1"

  ru_log_info "Checking TypeORM migrations..."

  local migration_status="unknown"
  local pending_migrations="[]"
  local validation_errors="[]"

  # Find migration files
  local migrations_dir=""
  if [ -d "$project_dir/src/migrations" ]; then
    migrations_dir="$project_dir/src/migrations"
  elif [ -d "$project_dir/migrations" ]; then
    migrations_dir="$project_dir/migrations"
  fi

  local destructive_ops="[]"

  if [ -n "$migrations_dir" ] && [ -d "$migrations_dir" ]; then
    migration_status="found"

    local migration_files
    migration_files=$(find "$migrations_dir" -name "*.ts" -o -name "*.js" 2>/dev/null || echo "")

    if [ -n "$migration_files" ]; then
      while IFS= read -r file; do
        if [ -f "$file" ]; then
          # Check for destructive operations
          if grep -qE "dropTable|dropColumn|queryRunner\.query.*DROP|queryRunner\.query.*TRUNCATE" "$file"; then
            local relative_path="${file#$project_dir/}"
            local operations
            operations=$(grep -E "dropTable|dropColumn|queryRunner\.query.*DROP|queryRunner\.query.*TRUNCATE" "$file" | head -5)

            local ops_json
            ops_json=$(echo "$operations" | jq -R . | jq -s .)

            local destructive_entry
            destructive_entry=$(jq -n \
              --arg file "$relative_path" \
              --argjson operations "$ops_json" \
              '{
                "file": $file,
                "operations": $operations
              }')

            destructive_ops=$(echo "$destructive_ops" | jq --argjson entry "$destructive_entry" '. + [$entry]')
          fi
        fi
      done <<< "$migration_files"
    fi
  else
    migration_status="not_found"
    validation_errors=$(echo "[]" | jq '. + ["No migrations directory found"]')
  fi

  jq -n \
    --arg status "$migration_status" \
    --argjson pending "$pending_migrations" \
    --argjson destructive "$destructive_ops" \
    --argjson errors "$validation_errors" \
    '{
      "migration_status": $status,
      "pending_migrations": $pending,
      "destructive_operations": $destructive,
      "validation_errors": $errors
    }'
}

# Check Drizzle migrations
check_drizzle() {
  local project_dir="$1"

  ru_log_info "Checking Drizzle migrations..."

  local migration_status="unknown"
  local pending_migrations="[]"
  local validation_errors="[]"

  # Find migration directory
  local migrations_dir=""
  if [ -d "$project_dir/drizzle" ]; then
    migrations_dir="$project_dir/drizzle"
  elif [ -d "$project_dir/migrations" ]; then
    migrations_dir="$project_dir/migrations"
  fi

  local destructive_ops="[]"

  if [ -n "$migrations_dir" ] && [ -d "$migrations_dir" ]; then
    migration_status="found"

    local migration_files
    migration_files=$(find "$migrations_dir" -name "*.sql" 2>/dev/null || echo "")

    if [ -n "$migration_files" ]; then
      while IFS= read -r file; do
        if [ -f "$file" ]; then
          # Check for destructive SQL
          if grep -qiE "DROP TABLE|DROP COLUMN|TRUNCATE|DELETE FROM" "$file"; then
            local relative_path="${file#$project_dir/}"
            local operations
            operations=$(grep -iE "DROP TABLE|DROP COLUMN|TRUNCATE|DELETE FROM" "$file" | head -5)

            local ops_json
            ops_json=$(echo "$operations" | jq -R . | jq -s .)

            local destructive_entry
            destructive_entry=$(jq -n \
              --arg file "$relative_path" \
              --argjson operations "$ops_json" \
              '{
                "file": $file,
                "operations": $operations
              }')

            destructive_ops=$(echo "$destructive_ops" | jq --argjson entry "$destructive_entry" '. + [$entry]')
          fi
        fi
      done <<< "$migration_files"
    fi
  else
    migration_status="not_found"
    validation_errors=$(echo "[]" | jq '. + ["No migrations directory found"]')
  fi

  jq -n \
    --arg status "$migration_status" \
    --argjson pending "$pending_migrations" \
    --argjson destructive "$destructive_ops" \
    --argjson errors "$validation_errors" \
    '{
      "migration_status": $status,
      "pending_migrations": $pending,
      "destructive_operations": $destructive,
      "validation_errors": $errors
    }'
}

# Check Django migrations
check_django() {
  local project_dir="$1"

  ru_log_info "Checking Django migrations..."

  local migration_status="unknown"
  local pending_migrations="[]"
  local validation_errors="[]"

  # Check if manage.py exists
  if [ ! -f "$project_dir/manage.py" ]; then
    validation_errors=$(echo "[]" | jq '. + ["manage.py not found"]')
    migration_status="not_found"
  else
    # Check if python3 is available
    if ! command -v python3 &>/dev/null; then
      ru_log_warn "python3 not found, skipping Django CLI checks"
      validation_errors=$(echo "$validation_errors" | jq '. + ["python3 not available"]')
    else
      # Check for unapplied migrations
      local showmigrations_output
      showmigrations_output=$(cd "$project_dir" && python3 manage.py showmigrations 2>&1 || echo "")

      if echo "$showmigrations_output" | grep -q "\[ \]"; then
        migration_status="pending"

        # Extract pending migrations
        local pending_list
        pending_list=$(echo "$showmigrations_output" | grep "\[ \]" | sed 's/.*\[ \] //' || echo "")

        if [ -n "$pending_list" ]; then
          pending_migrations=$(echo "$pending_list" | jq -R . | jq -s .)
        fi
      else
        migration_status="up_to_date"
      fi
    fi
  fi

  # Check migration files for destructive operations
  local destructive_ops="[]"
  local migration_files
  migration_files=$(find "$project_dir" -path "*/migrations/*.py" -type f 2>/dev/null | grep -v "__pycache__" | grep -v "__init__.py" || echo "")

  if [ -n "$migration_files" ]; then
    while IFS= read -r file; do
      if [ -f "$file" ]; then
        # Check for destructive operations
        if grep -qE "migrations\.DeleteModel|migrations\.RemoveField|migrations\.RunSQL.*DROP|migrations\.RunSQL.*TRUNCATE" "$file"; then
          local relative_path="${file#$project_dir/}"
          local operations
          operations=$(grep -E "migrations\.DeleteModel|migrations\.RemoveField|migrations\.RunSQL.*DROP|migrations\.RunSQL.*TRUNCATE" "$file" | head -5)

          local ops_json
          ops_json=$(echo "$operations" | jq -R . | jq -s .)

          local destructive_entry
          destructive_entry=$(jq -n \
            --arg file "$relative_path" \
            --argjson operations "$ops_json" \
            '{
              "file": $file,
              "operations": $operations
            }')

          destructive_ops=$(echo "$destructive_ops" | jq --argjson entry "$destructive_entry" '. + [$entry]')
        fi
      fi
    done <<< "$migration_files"
  fi

  jq -n \
    --arg status "$migration_status" \
    --argjson pending "$pending_migrations" \
    --argjson destructive "$destructive_ops" \
    --argjson errors "$validation_errors" \
    '{
      "migration_status": $status,
      "pending_migrations": $pending,
      "destructive_operations": $destructive,
      "validation_errors": $errors
    }'
}

# Check migration naming conventions
check_naming_conventions() {
  local migrations_dir="$1"
  local orm="$2"

  local issues="[]"

  # Different ORMs have different naming patterns
  case "$orm" in
    prisma)
      # Prisma: timestamp-based directory names
      local dirs
      dirs=$(find "$migrations_dir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null || echo "")

      if [ -n "$dirs" ]; then
        while IFS= read -r dir; do
          local dirname
          dirname=$(basename "$dir")

          # Should match: 20230101120000_migration_name
          if ! echo "$dirname" | grep -qE "^[0-9]{14}_"; then
            issues=$(echo "$issues" | jq --arg dir "$dirname" '. + ["Invalid naming: " + $dir]')
          fi
        done <<< "$dirs"
      fi
      ;;

    alembic|typeorm|drizzle)
      # Should have timestamps in filenames
      local files
      files=$(find "$migrations_dir" -type f 2>/dev/null || echo "")

      if [ -n "$files" ]; then
        while IFS= read -r file; do
          local filename
          filename=$(basename "$file")

          if ! echo "$filename" | grep -qE "^[0-9]+"; then
            issues=$(echo "$issues" | jq --arg file "$filename" '. + ["Missing timestamp: " + $file]')
          fi
        done <<< "$files"
      fi
      ;;
  esac

  echo "$issues"
}

# Generate recommendations
generate_recommendations() {
  local orm="$1"
  local check_result="$2"

  local recommendations="[]"

  local destructive_count
  destructive_count=$(echo "$check_result" | jq '.destructive_operations | length')

  if [ "$destructive_count" -gt 0 ]; then
    recommendations=$(echo "$recommendations" | jq '. + ["Review destructive operations carefully before applying"]')
    recommendations=$(echo "$recommendations" | jq '. + ["Ensure database backups exist before running migrations"]')
  fi

  local pending_count
  pending_count=$(echo "$check_result" | jq '.pending_migrations | length')

  if [ "$pending_count" -gt 0 ]; then
    recommendations=$(echo "$recommendations" | jq '. + ["Apply pending migrations in a staging environment first"]')
  fi

  local error_count
  error_count=$(echo "$check_result" | jq '.validation_errors | length')

  if [ "$error_count" -gt 0 ]; then
    recommendations=$(echo "$recommendations" | jq '. + ["Fix validation errors before proceeding"]')
  fi

  echo "$recommendations"
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Running schema migration governor in: $project_dir"

  cd "$project_dir"

  # Detect ORM
  local orm_detected
  orm_detected=$(detect_orm "$project_dir")

  ru_log_info "Detected ORM: $orm_detected"

  # Run ORM-specific checks
  local check_result="{}"

  case "$orm_detected" in
    prisma)
      check_result=$(check_prisma "$project_dir")
      ;;
    alembic)
      check_result=$(check_alembic "$project_dir")
      ;;
    typeorm)
      check_result=$(check_typeorm "$project_dir")
      ;;
    drizzle)
      check_result=$(check_drizzle "$project_dir")
      ;;
    django)
      check_result=$(check_django "$project_dir")
      ;;
    *)
      ru_log_warn "Unknown or unsupported ORM"
      check_result=$(jq -n '{
        "migration_status": "unknown",
        "pending_migrations": [],
        "destructive_operations": [],
        "validation_errors": ["No supported ORM detected"]
      }')
      ;;
  esac

  # Check rollback capability (presence of down migrations)
  local rollback_capable=false
  if [ "$orm_detected" = "typeorm" ] || [ "$orm_detected" = "alembic" ]; then
    # These ORMs support down migrations
    rollback_capable=true
  fi

  # Generate recommendations
  local recommendations
  recommendations=$(generate_recommendations "$orm_detected" "$check_result")

  # Output final JSON
  jq -n \
    --arg orm "$orm_detected" \
    --argjson result "$check_result" \
    --argjson rollback_capable "$rollback_capable" \
    --argjson recommendations "$recommendations" \
    '{
      "orm_detected": $orm,
      "migration_status": $result.migration_status,
      "pending_migrations": $result.pending_migrations,
      "destructive_operations": $result.destructive_operations,
      "rollback_capable": $rollback_capable,
      "validation_errors": $result.validation_errors,
      "recommendations": $recommendations,
      "timestamp": (now | strftime("%Y-%m-%dT%H:%M:%SZ"))
    }'
}

# Self-test mode
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  if [ "${1:-}" = "--check-deps" ]; then
    skill_check_deps
  elif [ "${1:-}" = "--name" ]; then
    skill_name
  elif [ "${1:-}" = "--version" ]; then
    skill_version
  else
    skill_run "${@}"
  fi
fi
