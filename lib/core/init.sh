#!/usr/bin/env bash
# Ralph Ultra - Project Initialization Module
# Handles project creation, fix integration, and skill deployment

set -euo pipefail

# Source dependencies
if [[ -z "${RALPH_ULTRA_HOME:-}" ]]; then
    RALPH_ULTRA_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fi

source "${RALPH_ULTRA_HOME}/lib/core/platform.sh"
source "${RALPH_ULTRA_HOME}/lib/core/json.sh"
source "${RALPH_ULTRA_HOME}/lib/core/logger.sh"

# Initialize a new Ralph Ultra project
# Arguments: project_name, template, target_dir
ru_init_project() {
    local project_name="$1"
    local template="$2"
    local target_dir="$3"

    ru_log_info "Initializing Ralph Ultra project: $project_name"
    ru_log_info "Template: $template"
    ru_log_info "Target: $target_dir"

    # Create target directory
    if [[ -e "$target_dir" ]]; then
        ru_log_error "Directory already exists: $target_dir"
        return 1
    fi

    mkdir -p "$target_dir"
    cd "$target_dir"

    # Create .ralph-ultra structure
    ru_log_info "Creating .ralph-ultra directory structure..."
    mkdir -p .ralph-ultra/{skills,sessions,baselines,cache}

    # Deploy skills
    ru_log_info "Deploying skills..."
    ru_init_deploy_skills

    # Copy template CLAUDE.md
    ru_log_info "Installing CLAUDE.md template..."
    local template_file="${RALPH_ULTRA_HOME}/templates/CLAUDE.md.${template}"

    # Fallback to default if template doesn't exist
    if [[ ! -f "$template_file" ]]; then
        ru_log_warn "Template not found: $template, using default"
        template_file="${RALPH_ULTRA_HOME}/templates/CLAUDE.md.default"
    fi

    if [[ ! -f "$template_file" ]]; then
        ru_log_error "Default template not found: $template_file"
        return 1
    fi

    cp "$template_file" ./CLAUDE.md

    # Substitute project name in CLAUDE.md
    ru_platform_sed_i "s/{{PROJECT_NAME}}/${project_name}/g" ./CLAUDE.md
    ru_platform_sed_i "s/{{DATE}}/$(date +%Y-%m-%d)/g" ./CLAUDE.md

    # Copy enhanced_prompt.md
    local enhanced_prompt="${RALPH_ULTRA_HOME}/templates/enhanced_prompt.md"
    if [[ -f "$enhanced_prompt" ]]; then
        cp "$enhanced_prompt" ./.ralph-ultra/enhanced_prompt.md
    fi

    # Create initial prd.json
    ru_log_info "Creating initial PRD..."
    local prd
    prd=$(ru_json_create)
    prd=$(echo "$prd" | jq --arg v "1.0.0" '. + {version: $v}')
    prd=$(echo "$prd" | jq --arg n "$project_name" '. + {project_name: $n}')
    prd=$(echo "$prd" | jq --arg b "main" '. + {branch: $b}')
    prd=$(echo "$prd" | jq --arg d "New Ralph Ultra project" '. + {description: $d}')
    prd=$(echo "$prd" | jq '. + {stories: []}')

    echo "$prd" | jq '.' > .ralph-ultra/prd.json

    # Create config.json
    ru_log_info "Creating configuration..."
    local config
    config=$(ru_json_create)
    config=$(echo "$config" | jq --arg v "1.0.0" '. + {version: $v}')
    config=$(echo "$config" | jq '. + {tool: "claude"}')

    # Security settings
    local security
    security=$(ru_json_create)
    security=$(echo "$security" | jq '. + {mode: "standard"}')
    config=$(echo "$config" | jq --argjson s "$security" '. + {security: $s}')

    # Loop settings
    local loop
    loop=$(ru_json_create)
    loop=$(echo "$loop" | jq '. + {max_iterations: 20}')
    loop=$(echo "$loop" | jq '. + {backoff_base: 2}')
    loop=$(echo "$loop" | jq '. + {circuit_breaker: 3}')
    config=$(echo "$config" | jq --argjson l "$loop" '. + {loop: $l}')

    # Skills settings
    local skills_config
    skills_config=$(ru_json_create)

    local pre_flight
    pre_flight=$(ru_json_array)
    pre_flight=$(echo "$pre_flight" | jq '. += ["environment-doctor", "deep-codebase-navigator"]')

    local post_story
    post_story=$(ru_json_array)
    post_story=$(echo "$post_story" | jq '. += ["security-auditor"]')

    skills_config=$(echo "$skills_config" | jq --argjson pf "$pre_flight" '. + {pre_flight: $pf}')
    skills_config=$(echo "$skills_config" | jq --argjson ps "$post_story" '. + {post_story: $ps}')
    config=$(echo "$config" | jq --argjson sk "$skills_config" '. + {skills: $sk}')

    # Cost settings
    local cost
    cost=$(ru_json_create)
    cost=$(echo "$cost" | jq '. + {model: "claude-sonnet-4"}')
    cost=$(echo "$cost" | jq '. + {input_rate: 3.0}')
    cost=$(echo "$cost" | jq '. + {output_rate: 15.0}')
    config=$(echo "$config" | jq --argjson c "$cost" '. + {cost: $c}')

    echo "$config" | jq '.' > .ralph-ultra/config.json

    # Create/update .gitignore
    ru_log_info "Updating .gitignore..."
    local gitignore_entries=(
        ".ralph-ultra/sessions/"
        ".ralph-ultra/cache/"
        ".ralph-ultra/baselines/*.snapshot"
    )

    local gitignore_file=".gitignore"
    if [[ ! -f "$gitignore_file" ]]; then
        touch "$gitignore_file"
    fi

    for entry in "${gitignore_entries[@]}"; do
        if ! grep -qF "$entry" "$gitignore_file"; then
            echo "$entry" >> "$gitignore_file"
        fi
    done

    # Success message
    echo ""
    ru_log_success "Ralph Ultra project initialized: $project_name"
    echo ""
    echo -e "${_RU_COLOR_BOLD}Next steps:${_RU_COLOR_NC}"
    echo "  1. cd $target_dir"
    echo "  2. ralph-ultra prd          # Create your PRD"
    echo "  3. ralph-ultra run          # Start development loop"
    echo ""
    echo -e "${_RU_COLOR_BOLD}Files created:${_RU_COLOR_NC}"
    echo "  - CLAUDE.md                 # Project instructions"
    echo "  - .ralph-ultra/config.json  # Configuration"
    echo "  - .ralph-ultra/prd.json     # Product requirements"
    echo "  - .ralph-ultra/skills/      # Automation skills"
    echo ""
}

# Add Ralph Ultra to existing project
# Arguments: target_dir, analyze_flag (0|1)
ru_init_fix() {
    local target_dir="$1"
    local analyze="${2:-0}"

    ru_log_info "Adding Ralph Ultra to existing project: $target_dir"

    cd "$target_dir"

    # Verify this is an existing project
    local project_detected=0
    local project_type="unknown"
    local framework=""
    local package_manager=""

    if [[ -f "package.json" ]]; then
        project_detected=1
        project_type="node"

        # Detect framework
        if [[ -f "next.config.js" ]] || [[ -f "next.config.mjs" ]] || [[ -f "next.config.ts" ]]; then
            framework="nextjs"
        elif grep -q '"react"' package.json 2>/dev/null; then
            framework="react"
        elif grep -q '"vue"' package.json 2>/dev/null; then
            framework="vue"
        else
            framework="node"
        fi

        # Detect package manager
        if [[ -f "pnpm-lock.yaml" ]]; then
            package_manager="pnpm"
        elif [[ -f "yarn.lock" ]]; then
            package_manager="yarn"
        elif [[ -f "bun.lockb" ]]; then
            package_manager="bun"
        else
            package_manager="npm"
        fi
    elif [[ -f "pyproject.toml" ]] || [[ -f "setup.py" ]] || [[ -f "requirements.txt" ]]; then
        project_detected=1
        project_type="python"

        if grep -q "django" pyproject.toml requirements.txt setup.py 2>/dev/null; then
            framework="django"
        elif grep -q "flask" pyproject.toml requirements.txt setup.py 2>/dev/null; then
            framework="flask"
        elif grep -q "fastapi" pyproject.toml requirements.txt setup.py 2>/dev/null; then
            framework="fastapi"
        else
            framework="python"
        fi

        # Detect Python package manager
        if [[ -f "poetry.lock" ]]; then
            package_manager="poetry"
        elif [[ -f "Pipfile" ]]; then
            package_manager="pipenv"
        else
            package_manager="pip"
        fi
    elif [[ -f "go.mod" ]]; then
        project_detected=1
        project_type="go"
        framework="go"
        package_manager="go"
    elif [[ -f "Cargo.toml" ]]; then
        project_detected=1
        project_type="rust"
        framework="rust"
        package_manager="cargo"
    elif [[ -f "pubspec.yaml" ]]; then
        project_detected=1
        project_type="flutter"
        framework="flutter"
        package_manager="flutter"
    fi

    if [[ $project_detected -eq 0 ]]; then
        ru_log_error "No project detected in $target_dir"
        ru_log_error "Expected to find: package.json, pyproject.toml, go.mod, Cargo.toml, or pubspec.yaml"
        return 1
    fi

    ru_log_success "Detected: $project_type project ($framework)"

    # Create .ralph-ultra structure if it doesn't exist
    if [[ -d ".ralph-ultra" ]]; then
        ru_log_warn ".ralph-ultra directory already exists, updating..."
    else
        ru_log_info "Creating .ralph-ultra directory structure..."
        mkdir -p .ralph-ultra/{skills,sessions,baselines,cache}
    fi

    # Deploy skills
    ru_log_info "Deploying skills..."
    ru_init_deploy_skills

    # Copy CLAUDE.md if it doesn't exist
    if [[ ! -f "CLAUDE.md" ]]; then
        ru_log_info "Installing CLAUDE.md template..."
        local template_file="${RALPH_ULTRA_HOME}/templates/CLAUDE.md.fix"

        if [[ ! -f "$template_file" ]]; then
            template_file="${RALPH_ULTRA_HOME}/templates/CLAUDE.md.default"
        fi

        if [[ ! -f "$template_file" ]]; then
            ru_log_error "Template not found: $template_file"
            return 1
        fi

        cp "$template_file" ./CLAUDE.md
        ru_platform_sed_i "s/{{PROJECT_NAME}}/$(basename "$(pwd)")/g" ./CLAUDE.md
        ru_platform_sed_i "s/{{DATE}}/$(date +%Y-%m-%d)/g" ./CLAUDE.md
        ru_platform_sed_i "s/{{PROJECT_TYPE}}/${project_type}/g" ./CLAUDE.md
        ru_platform_sed_i "s/{{FRAMEWORK}}/${framework}/g" ./CLAUDE.md
        ru_platform_sed_i "s/{{PACKAGE_MANAGER}}/${package_manager}/g" ./CLAUDE.md
    else
        ru_log_info "CLAUDE.md already exists, skipping..."
    fi

    # Create config.json if it doesn't exist
    if [[ ! -f ".ralph-ultra/config.json" ]]; then
        ru_log_info "Creating configuration..."
        local config
        config=$(ru_json_create)
        config=$(echo "$config" | jq --arg v "1.0.0" '. + {version: $v}')
        config=$(echo "$config" | jq '. + {tool: "claude"}')

        # Security settings
        local security
        security=$(ru_json_create)
        security=$(echo "$security" | jq '. + {mode: "standard"}')
        config=$(echo "$config" | jq --argjson s "$security" '. + {security: $s}')

        # Loop settings
        local loop
        loop=$(ru_json_create)
        loop=$(echo "$loop" | jq '. + {max_iterations: 20}')
        loop=$(echo "$loop" | jq '. + {backoff_base: 2}')
        loop=$(echo "$loop" | jq '. + {circuit_breaker: 3}')
        config=$(echo "$config" | jq --argjson l "$loop" '. + {loop: $l}')

        # Skills settings
        local skills_config
        skills_config=$(ru_json_create)

        local pre_flight
        pre_flight=$(ru_json_array)
        pre_flight=$(echo "$pre_flight" | jq '. += ["environment-doctor", "deep-codebase-navigator"]')

        local post_story
        post_story=$(ru_json_array)
        post_story=$(echo "$post_story" | jq '. += ["security-auditor"]')

        skills_config=$(echo "$skills_config" | jq --argjson pf "$pre_flight" '. + {pre_flight: $pf}')
        skills_config=$(echo "$skills_config" | jq --argjson ps "$post_story" '. + {post_story: $ps}')
        config=$(echo "$config" | jq --argjson sk "$skills_config" '. + {skills: $sk}')

        # Cost settings
        local cost
        cost=$(ru_json_create)
        cost=$(echo "$cost" | jq '. + {model: "claude-sonnet-4"}')
        cost=$(echo "$cost" | jq '. + {input_rate: 3.0}')
        cost=$(echo "$cost" | jq '. + {output_rate: 15.0}')
        config=$(echo "$config" | jq --argjson c "$cost" '. + {cost: $c}')

        echo "$config" | jq '.' > .ralph-ultra/config.json
    fi

    # Create prd.json if it doesn't exist
    if [[ ! -f ".ralph-ultra/prd.json" ]]; then
        ru_log_info "Creating initial PRD..."
        local prd
        prd=$(ru_json_create)
        prd=$(echo "$prd" | jq --arg v "1.0.0" '. + {version: $v}')
        prd=$(echo "$prd" | jq --arg n "$(basename "$(pwd)")" '. + {project_name: $n}')
        prd=$(echo "$prd" | jq --arg b "main" '. + {branch: $b}')
        prd=$(echo "$prd" | jq --arg d "Existing project with Ralph Ultra" '. + {description: $d}')
        prd=$(echo "$prd" | jq '. + {stories: []}')

        echo "$prd" | jq '.' > .ralph-ultra/prd.json
    fi

    # Run analysis if requested
    if [[ $analyze -eq 1 ]]; then
        ru_log_info "Analyzing codebase..."
        local analysis_report=".ralph-ultra/analysis.json"

        local analysis
        analysis=$(ru_json_create)
        analysis=$(echo "$analysis" | jq --arg t "$project_type" '. + {type: $t}')
        analysis=$(echo "$analysis" | jq --arg f "$framework" '. + {framework: $f}')
        analysis=$(echo "$analysis" | jq --arg pm "$package_manager" '. + {package_manager: $pm}')

        # Count files by type
        local file_counts
        file_counts=$(ru_json_create)

        case "$project_type" in
            node)
                local js_count
                js_count=$(find . -type f -name "*.js" -not -path "*/node_modules/*" | wc -l | xargs)
                local ts_count
                ts_count=$(find . -type f -name "*.ts" -not -path "*/node_modules/*" | wc -l | xargs)
                local jsx_count
                jsx_count=$(find . -type f -name "*.jsx" -not -path "*/node_modules/*" | wc -l | xargs)
                local tsx_count
                tsx_count=$(find . -type f -name "*.tsx" -not -path "*/node_modules/*" | wc -l | xargs)

                file_counts=$(echo "$file_counts" | jq --argjson n "$js_count" '. + {js: $n}')
                file_counts=$(echo "$file_counts" | jq --argjson n "$ts_count" '. + {ts: $n}')
                file_counts=$(echo "$file_counts" | jq --argjson n "$jsx_count" '. + {jsx: $n}')
                file_counts=$(echo "$file_counts" | jq --argjson n "$tsx_count" '. + {tsx: $n}')
                ;;
            python)
                local py_count
                py_count=$(find . -type f -name "*.py" -not -path "*/.venv/*" -not -path "*/venv/*" | wc -l | xargs)
                file_counts=$(echo "$file_counts" | jq --argjson n "$py_count" '. + {py: $n}')
                ;;
            go)
                local go_count
                go_count=$(find . -type f -name "*.go" | wc -l | xargs)
                file_counts=$(echo "$file_counts" | jq --argjson n "$go_count" '. + {go: $n}')
                ;;
            rust)
                local rs_count
                rs_count=$(find . -type f -name "*.rs" | wc -l | xargs)
                file_counts=$(echo "$file_counts" | jq --argjson n "$rs_count" '. + {rs: $n}')
                ;;
            flutter)
                local dart_count
                dart_count=$(find . -type f -name "*.dart" -not -path "*/.dart_tool/*" | wc -l | xargs)
                file_counts=$(echo "$file_counts" | jq --argjson n "$dart_count" '. + {dart: $n}')
                ;;
        esac

        analysis=$(echo "$analysis" | jq --argjson fc "$file_counts" '. + {file_counts: $fc}')
        analysis=$(echo "$analysis" | jq --arg d "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '. + {analyzed_at: $d}')

        echo "$analysis" | jq '.' > "$analysis_report"
        ru_log_success "Analysis saved to $analysis_report"
    fi

    # Update .gitignore
    ru_log_info "Updating .gitignore..."
    local gitignore_entries=(
        ".ralph-ultra/sessions/"
        ".ralph-ultra/cache/"
        ".ralph-ultra/baselines/*.snapshot"
    )

    local gitignore_file=".gitignore"
    if [[ ! -f "$gitignore_file" ]]; then
        touch "$gitignore_file"
    fi

    for entry in "${gitignore_entries[@]}"; do
        if ! grep -qF "$entry" "$gitignore_file"; then
            echo "$entry" >> "$gitignore_file"
        fi
    done

    # Success message
    echo ""
    ru_log_success "Ralph Ultra added to project: $(basename "$(pwd)")"
    echo ""
    echo -e "${_RU_COLOR_BOLD}Project Details:${_RU_COLOR_NC}"
    echo "  Type: $project_type"
    echo "  Framework: $framework"
    echo "  Package Manager: $package_manager"
    echo ""
    echo -e "${_RU_COLOR_BOLD}Next steps:${_RU_COLOR_NC}"
    echo "  1. Review CLAUDE.md and customize for your project"
    echo "  2. ralph-ultra prd          # Define your requirements"
    echo "  3. ralph-ultra run          # Start development loop"
    echo ""
    if [[ $analyze -eq 1 ]]; then
        echo -e "${_RU_COLOR_BOLD}Analysis Report:${_RU_COLOR_NC}"
        echo "  See .ralph-ultra/analysis.json for details"
        echo ""
    fi
}

# Deploy skills from RALPH_ULTRA_HOME to project
ru_init_deploy_skills() {
    local source_dir="${RALPH_ULTRA_HOME}/lib/skills"
    local target_dir=".ralph-ultra/skills"

    if [[ ! -d "$source_dir" ]]; then
        ru_log_warn "Skills directory not found: $source_dir"
        return 0
    fi

    # Copy all skill files
    for skill_file in "$source_dir"/*.sh; do
        if [[ -f "$skill_file" ]]; then
            cp "$skill_file" "$target_dir/"
        fi
    done

    # Create manifest
    local manifest
    manifest=$(ru_json_create)
    manifest=$(echo "$manifest" | jq --arg v "1.0.0" '. + {version: $v}')

    local skills_array
    skills_array=$(ru_json_array)

    for skill_file in "$target_dir"/*.sh; do
        if [[ -f "$skill_file" ]]; then
            local skill_name
            skill_name=$(basename "$skill_file" .sh)

            local skill_entry
            skill_entry=$(ru_json_create)
            skill_entry=$(echo "$skill_entry" | jq --arg n "$skill_name" '. + {name: $n}')
            skill_entry=$(echo "$skill_entry" | jq --arg v "1.0.0" '. + {version: $v}')
            skill_entry=$(echo "$skill_entry" | jq --arg f "$(basename "$skill_file")" '. + {file: $f}')

            skills_array=$(echo "$skills_array" | jq --argjson s "$skill_entry" '. += [$s]')
        fi
    done

    manifest=$(echo "$manifest" | jq --argjson s "$skills_array" '. + {skills: $s}')
    manifest=$(echo "$manifest" | jq --arg d "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '. + {deployed_at: $d}')

    echo "$manifest" | jq '.' > "$target_dir/manifest.json"

    local skill_count
    skill_count=$(echo "$skills_array" | jq 'length')
    ru_log_success "Deployed $skill_count skills"
}

# Check if current directory is a Ralph Ultra project
ru_init_check_project() {
    if [[ ! -d ".ralph-ultra" ]]; then
        return 1
    fi

    if [[ ! -f ".ralph-ultra/config.json" ]]; then
        return 1
    fi

    return 0
}
