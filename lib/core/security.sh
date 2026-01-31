#!/usr/bin/env bash
# Ralph Ultra - Three-Tier Security Model
# Modes: sandbox (read-only), standard (allowlist), yolo (unrestricted)

set -euo pipefail

# Source dependencies
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/core/platform.sh
source "$SCRIPT_DIR/platform.sh"
# shellcheck source=lib/core/json.sh
source "$SCRIPT_DIR/json.sh"

# Security configuration
RU_SECURITY_MODE="${RU_SECURITY_MODE:-standard}"

# Initialize security from project config
ru_security_init() {
    local project_dir="${1:?Project directory required}"
    local config_file="$project_dir/.ralph-ultra/config.json"

    # Read security mode from config if it exists
    if [[ -f "$config_file" ]]; then
        local configured_mode
        configured_mode="$(jq -r '.security.mode // "standard"' "$config_file" 2>/dev/null || echo "standard")"

        # Validate mode
        case "$configured_mode" in
            sandbox|standard|yolo)
                RU_SECURITY_MODE="$configured_mode"
                ;;
            *)
                echo "Warning: Invalid security mode '$configured_mode' in config, using standard" >&2
                RU_SECURITY_MODE="standard"
                ;;
        esac
    fi

    # Environment variable overrides config file
    if [[ -n "${RU_SECURITY_MODE:-}" ]]; then
        case "$RU_SECURITY_MODE" in
            sandbox|standard|yolo)
                : # Valid mode, keep it
                ;;
            *)
                echo "Warning: Invalid RU_SECURITY_MODE '$RU_SECURITY_MODE', using standard" >&2
                RU_SECURITY_MODE="standard"
                ;;
        esac
    fi
}

# Get current security mode
ru_security_get_mode() {
    echo "$RU_SECURITY_MODE"
}

# Set security mode with validation
ru_security_set_mode() {
    local mode="${1:?Security mode required}"

    # Validate mode
    case "$mode" in
        sandbox|standard)
            RU_SECURITY_MODE="$mode"
            return 0
            ;;
        yolo)
            # Require interactive confirmation for yolo mode
            if [[ ! -t 0 ]]; then
                echo "Error: YOLO mode requires interactive terminal for confirmation" >&2
                return 1
            fi

            echo ""
            echo "╔════════════════════════════════════════════════════════════════╗"
            echo "║                    ⚠️  DANGER ZONE WARNING ⚠️                   ║"
            echo "╠════════════════════════════════════════════════════════════════╣"
            echo "║                                                                ║"
            echo "║  You are about to enable YOLO MODE which:                      ║"
            echo "║                                                                ║"
            echo "║  • Disables ALL command validation and restrictions            ║"
            echo "║  • Allows destructive operations (rm -rf, dd, mkfs, etc.)      ║"
            echo "║  • Permits network operations without review                   ║"
            echo "║  • Can modify ANY file on your system                          ║"
            echo "║  • May cause IRREVERSIBLE data loss                            ║"
            echo "║                                                                ║"
            echo "║  This mode should ONLY be used when you:                       ║"
            echo "║  • Fully trust the AI agent's decision-making                  ║"
            echo "║  • Have complete backups of all important data                 ║"
            echo "║  • Understand the risks of autonomous execution                ║"
            echo "║  • Are willing to accept responsibility for any damage         ║"
            echo "║                                                                ║"
            echo "╚════════════════════════════════════════════════════════════════╝"
            echo ""
            echo -n "Type 'I UNDERSTAND THE RISKS' to enable YOLO mode: "

            # Read from /dev/tty to ensure we get user input even if stdin is redirected
            local confirmation
            read -r confirmation </dev/tty

            if [[ "$confirmation" == "I UNDERSTAND THE RISKS" ]]; then
                RU_SECURITY_MODE="yolo"
                echo ""
                echo "⚠️  YOLO MODE ENABLED - All safety restrictions disabled ⚠️"
                echo ""
                return 0
            else
                echo ""
                echo "Confirmation failed. YOLO mode NOT enabled."
                echo "Security mode remains: $RU_SECURITY_MODE"
                echo ""
                return 1
            fi
            ;;
        *)
            echo "Error: Invalid security mode '$mode'. Must be: sandbox, standard, or yolo" >&2
            return 1
            ;;
    esac
}

# Get CLI flags for the current security mode + tool
ru_security_get_flags() {
    local tool="${1:?Tool name required}"

    case "$RU_SECURITY_MODE" in
        sandbox|standard)
            # No extra flags needed - standard permissions apply
            echo ""
            ;;
        yolo)
            case "$tool" in
                claude)
                    echo "--dangerously-skip-permissions"
                    ;;
                amp)
                    echo "--dangerously-allow-all"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        *)
            echo ""
            ;;
    esac
}

# Validate a command against the security policy
ru_security_validate_cmd() {
    local command="${1:?Command required}"

    case "$RU_SECURITY_MODE" in
        yolo)
            # Everything allowed
            return 0
            ;;
        sandbox|standard)
            # Check blocked patterns first (applies to both modes)
            local pattern
            for pattern in "${_RU_SECURITY_BLOCKED_PATTERNS[@]}"; do
                if [[ "$command" =~ $pattern ]]; then
                    echo "BLOCKED: Command matches dangerous pattern: $pattern" >&2
                    return 1
                fi
            done

            # In standard mode, also check allowlist
            if [[ "$RU_SECURITY_MODE" == "standard" ]]; then
                local allowed_pattern
                local is_allowed=0

                for allowed_pattern in "${_RU_SECURITY_ALLOWED_PATTERNS[@]}"; do
                    if [[ "$command" =~ $allowed_pattern ]]; then
                        is_allowed=1
                        break
                    fi
                done

                if [[ "$is_allowed" -eq 0 ]]; then
                    echo "BLOCKED: Command not in allowlist for standard mode" >&2
                    return 1
                fi
            fi

            return 0
            ;;
        *)
            echo "Error: Unknown security mode '$RU_SECURITY_MODE'" >&2
            return 1
            ;;
    esac
}

# Generate Claude Code settings overlay for standard mode
ru_security_generate_settings() {
    local output_file="${1:?Output file required}"

    # Create settings JSON with proper allow/deny lists
    jq -n \
        --argjson allowed_commands "$(printf '%s\n' "${_RU_SECURITY_ALLOWED_PATTERNS[@]}" | jq -R . | jq -s .)" \
        --argjson blocked_commands "$(printf '%s\n' "${_RU_SECURITY_BLOCKED_PATTERNS[@]}" | jq -R . | jq -s .)" \
        '{
            "security": {
                "mode": "standard",
                "description": "Ralph Ultra standard security mode - allowlist-based command validation",
                "allowed_patterns": $allowed_commands,
                "blocked_patterns": $blocked_commands
            },
            "bash": {
                "validation": {
                    "enabled": true,
                    "check_dangerous_commands": true,
                    "require_confirmation": ["rm -rf", "dd if=", "mkfs.", "format", "> /dev/"]
                }
            }
        }' > "$output_file"
}

# Check if in dangerous mode (for warnings)
ru_security_is_dangerous() {
    [[ "$RU_SECURITY_MODE" == "yolo" ]]
}

# Display security mode banner
ru_security_banner() {
    # Colors for banner
    local color_green='\033[0;32m'
    local color_blue='\033[0;34m'
    local color_red='\033[1;31m'
    local color_bold='\033[1m'
    local color_nc='\033[0m'

    # Disable colors if NO_COLOR set or not a terminal
    if [[ -n "${NO_COLOR:-}" ]] || [[ ! -t 1 ]]; then
        color_green=''
        color_blue=''
        color_red=''
        color_bold=''
        color_nc=''
    fi

    case "$RU_SECURITY_MODE" in
        sandbox)
            printf "%b%s%b Security Mode: %bSANDBOX%b (read-only, maximum safety)\n" \
                "$color_bold" "🔒" "$color_nc" "$color_green" "$color_nc"
            ;;
        standard)
            printf "%b%s%b Security Mode: %bSTANDARD%b (allowlist-based validation)\n" \
                "$color_bold" "🛡️" "$color_nc" "$color_blue" "$color_nc"
            ;;
        yolo)
            printf "%b%s WARNING: YOLO MODE ACTIVE - ALL SAFETY RESTRICTIONS DISABLED %s%b\n" \
                "$color_red" "⚠️⚠️⚠️" "⚠️⚠️⚠️" "$color_nc"
            printf "%b%s%b Security Mode: %bYOLO%b (unrestricted, dangerous)\n" \
                "$color_bold" "💀" "$color_nc" "$color_red" "$color_nc"
            ;;
        *)
            printf "Security Mode: %bUNKNOWN%b (%s)\n" "$color_red" "$color_nc" "$RU_SECURITY_MODE"
            ;;
    esac
}

# Blocked command patterns (used by validate_cmd in sandbox/standard modes)
# These use regex, NOT substring matching
_RU_SECURITY_BLOCKED_PATTERNS=(
    '^rm[[:space:]]+(-[rRf]+[[:space:]]+)*/'   # rm -rf /
    '^rm[[:space:]]+(-[rRf]+[[:space:]]+)*~'   # rm -rf ~
    '^rm[[:space:]]+(-[rRf]+[[:space:]]+)*\$HOME' # rm -rf $HOME
    '>[[:space:]]*/dev/sd[a-z]'                # write to raw disk
    '>[[:space:]]*/dev/nvme'                   # write to NVMe
    'mkfs\.'                                   # format filesystem
    'dd[[:space:]]+.*of=/dev/'                 # dd to device
    ':\(\)\{.*\}.*:'                           # fork bomb variants
    'chmod[[:space:]]+(-R[[:space:]]+)?777[[:space:]]+/' # chmod 777 /
    'curl.*\|[[:space:]]*(ba)?sh'              # curl pipe to shell
    'wget.*\|[[:space:]]*(ba)?sh'              # wget pipe to shell
    'python[23]?[[:space:]]+-c.*os\.system'    # python system exec
    'eval[[:space:]]+'                         # eval usage
    '(^|[[:space:]])sudo[[:space:]]+'          # sudo usage (in sandbox/standard)
    '^>[[:space:]]*/etc/'                      # write to /etc
    '^>[[:space:]]*/usr/'                      # write to /usr
    '^>[[:space:]]*/bin/'                      # write to /bin
    '^>[[:space:]]*/sbin/'                     # write to /sbin
    '^>[[:space:]]*/boot/'                     # write to /boot
    'nc[[:space:]]+.*-e'                       # netcat with exec
    'nc[[:space:]]+.*-c'                       # netcat with command
    '/dev/tcp/.*exec'                          # bash reverse shell
    'awk.*system'                              # awk system calls
    'perl.*system'                             # perl system calls
    'ruby.*system'                             # ruby system calls
    'node.*child_process'                      # node command exec
)

# Allowed commands in standard mode (allowlist approach)
_RU_SECURITY_ALLOWED_PATTERNS=(
    # Package managers - build/test/install only
    '^(npm|yarn|pnpm|bun)[[:space:]]+(run|test|install|build|lint|start|dev|ci)'
    '^(pip|poetry|pdm|uv)[[:space:]]+(install|run|test)'
    '^pytest'
    '^python[23]?[[:space:]]+-m[[:space:]]+(pytest|unittest|mypy|black|ruff|flake8|pylint)'
    '^cargo[[:space:]]+(build|test|check|clippy|fmt|run)'
    '^go[[:space:]]+(build|test|vet|fmt|run)'
    '^flutter[[:space:]]+(test|build|analyze|run)'
    '^dart[[:space:]]+(analyze|test|format)'
    '^mvn[[:space:]]+(test|compile|package|verify)'
    '^gradle[[:space:]]+(test|build|check)'

    # Version control (safe operations only)
    '^git[[:space:]]+(add|commit|push|pull|fetch|status|diff|log|branch|checkout|merge|rebase|stash|tag|show|remote)'
    '^gh[[:space:]]+(pr|issue|repo|auth|status)'

    # Linters and formatters
    '^(eslint|prettier|tsc|biome|rome)[[:space:]]+'
    '^(ruff|black|mypy|flake8|pylint)[[:space:]]+'
    '^(rustfmt|clippy)[[:space:]]+'
    '^(gofmt|golint|go-vet)[[:space:]]+'

    # File operations (read-only and safe write)
    '^(ls|cat|head|tail|wc|sort|uniq|grep|find|echo|printf|true|false)[[:space:]]+'
    '^(less|more|file|stat|du|df)[[:space:]]+'
    '^mkdir[[:space:]]+(-p[[:space:]]+)?[^/]'   # mkdir but not at root
    '^cp[[:space:]]+(-[rRv]+[[:space:]]+)?[^/]' # cp but not from/to root
    '^mv[[:space:]]+[^/]'                       # mv but not from/to root
    '^touch[[:space:]]+[^/]'                    # touch but not at root
    '^chmod[[:space:]]+[0-7]{3}[[:space:]]+[^/]' # chmod with explicit perms, not root
    '^chown[[:space:]]+[^/]'                    # chown but not root

    # Text processing
    '^(sed|awk|cut|tr|paste|join|diff|patch)[[:space:]]+'
    '^jq[[:space:]]+'
    '^yq[[:space:]]+'

    # Build tools
    '^make[[:space:]]+(test|build|clean|all)'
    '^cmake[[:space:]]+'
    '^ninja[[:space:]]+'

    # Docker (inspect/list only, no exec/run)
    '^docker[[:space:]]+(ps|images|inspect|logs|build|compose[[:space:]]+up)'
    '^docker-compose[[:space:]]+(up|down|ps|logs)'

    # Cloud CLIs (read operations)
    '^(aws|gcloud|az)[[:space:]]+(list|describe|get|show)'

    # Misc safe tools
    '^(curl|wget)[[:space:]]+[^|]*$'            # curl/wget without pipe
    '^env[[:space:]]+'
    '^printenv[[:space:]]+'
    '^date[[:space:]]+'
    '^time[[:space:]]+'
    '^which[[:space:]]+'
    '^whereis[[:space:]]+'
    '^pwd$'
    '^cd[[:space:]]+'
    '^sleep[[:space:]]+'
    '^basename[[:space:]]+'
    '^dirname[[:space:]]+'
)

# Export all functions for subshells
export -f ru_security_init
export -f ru_security_get_mode
export -f ru_security_set_mode
export -f ru_security_get_flags
export -f ru_security_validate_cmd
export -f ru_security_generate_settings
export -f ru_security_is_dangerous
export -f ru_security_banner
