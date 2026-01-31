#!/usr/bin/env bash
# Ralph Ultra — Uninstaller
# Removes Ralph Ultra installation cleanly
# Usage: ./uninstall.sh [--keep-config] [--keep-sessions]

set -euo pipefail

# ─── Configuration ──────────────────────────────────────────────────────────────

INSTALL_DIR="${RALPH_ULTRA_HOME:-${HOME}/.ralph-ultra}"
BIN_DIR="${HOME}/.local/bin"
KEEP_CONFIG=false
KEEP_SESSIONS=false

# ─── Colors ─────────────────────────────────────────────────────────────────────

if [[ -t 1 ]] && [[ -z "${NO_COLOR:-}" ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BOLD='\033[1m'
    NC='\033[0m'
else
    RED='' GREEN='' YELLOW='' BLUE='' BOLD='' NC=''
fi

info()  { printf "${GREEN}[INFO]${NC}  %s\n" "$1"; }
warn()  { printf "${YELLOW}[WARN]${NC}  %s\n" "$1"; }
error() { printf "${RED}[ERROR]${NC} %s\n" "$1" >&2; }

# ─── Parse Arguments ────────────────────────────────────────────────────────────

while [[ $# -gt 0 ]]; do
    case "$1" in
        --keep-config)
            KEEP_CONFIG=true
            shift
            ;;
        --keep-sessions)
            KEEP_SESSIONS=true
            shift
            ;;
        --help|-h)
            printf "${BOLD}Ralph Ultra Uninstaller${NC}\n\n"
            echo "Usage: ./uninstall.sh [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --keep-config     Preserve global config.json"
            echo "  --keep-sessions   Preserve session logs"
            echo "  -h, --help        Show this help"
            exit 0
            ;;
        *)
            error "Unknown option: $1"
            exit 1
            ;;
    esac
done

# ─── Verify Installation ────────────────────────────────────────────────────────

printf "\n${BOLD}Ralph Ultra Uninstaller${NC}\n"
printf "════════════════════════════════════════\n\n"

if [[ ! -d "$INSTALL_DIR" ]]; then
    warn "Ralph Ultra installation not found at $INSTALL_DIR"
    warn "Nothing to uninstall."
    exit 0
fi

if [[ -f "$INSTALL_DIR/VERSION" ]]; then
    INSTALLED_VERSION="$(cat "$INSTALL_DIR/VERSION")"
    info "Found Ralph Ultra v$INSTALLED_VERSION at $INSTALL_DIR"
else
    info "Found Ralph Ultra at $INSTALL_DIR (version unknown)"
fi

# ─── Confirmation ────────────────────────────────────────────────────────────────

printf "\n${YELLOW}This will remove:${NC}\n"
echo "  - Ralph Ultra installation at $INSTALL_DIR"
echo "  - CLI symlink at $BIN_DIR/ralph-ultra"
echo "  - Claude Code plugin (if installed)"
if [[ "$KEEP_CONFIG" == "true" ]]; then
    echo "  (keeping: config.json)"
fi
if [[ "$KEEP_SESSIONS" == "true" ]]; then
    echo "  (keeping: session logs)"
fi
echo ""

printf "Continue? [y/N] "
read -r CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    info "Uninstall cancelled."
    exit 0
fi

# ─── Backup Config (if keeping) ─────────────────────────────────────────────────

BACKUP_DIR=""
if [[ "$KEEP_CONFIG" == "true" ]] && [[ -f "$INSTALL_DIR/config.json" ]]; then
    BACKUP_DIR="$(mktemp -d)"
    cp "$INSTALL_DIR/config.json" "$BACKUP_DIR/config.json"
    info "Backed up config to $BACKUP_DIR/config.json"
fi

if [[ "$KEEP_SESSIONS" == "true" ]] && [[ -d "$INSTALL_DIR/sessions" ]]; then
    if [[ -z "$BACKUP_DIR" ]]; then
        BACKUP_DIR="$(mktemp -d)"
    fi
    cp -r "$INSTALL_DIR/sessions" "$BACKUP_DIR/sessions"
    info "Backed up sessions to $BACKUP_DIR/sessions/"
fi

# ─── Remove Symlink ─────────────────────────────────────────────────────────────

if [[ -L "$BIN_DIR/ralph-ultra" ]]; then
    rm "$BIN_DIR/ralph-ultra"
    info "Removed symlink: $BIN_DIR/ralph-ultra"
elif [[ -f "$BIN_DIR/ralph-ultra" ]]; then
    rm "$BIN_DIR/ralph-ultra"
    info "Removed binary: $BIN_DIR/ralph-ultra"
fi

# ─── Remove Claude Code Plugin ──────────────────────────────────────────────────

CLAUDE_PLUGIN="${HOME}/.claude/commands/ralph-ultra.md"
if [[ -f "$CLAUDE_PLUGIN" ]]; then
    rm "$CLAUDE_PLUGIN"
    info "Removed Claude Code plugin"
fi

# ─── Remove Installation Directory ──────────────────────────────────────────────

rm -rf "$INSTALL_DIR"
info "Removed installation directory: $INSTALL_DIR"

# ─── Restore Backed-up Files ────────────────────────────────────────────────────

if [[ -n "$BACKUP_DIR" ]]; then
    mkdir -p "$INSTALL_DIR"

    if [[ "$KEEP_CONFIG" == "true" ]] && [[ -f "$BACKUP_DIR/config.json" ]]; then
        cp "$BACKUP_DIR/config.json" "$INSTALL_DIR/config.json"
        info "Restored config.json"
    fi

    if [[ "$KEEP_SESSIONS" == "true" ]] && [[ -d "$BACKUP_DIR/sessions" ]]; then
        cp -r "$BACKUP_DIR/sessions" "$INSTALL_DIR/sessions"
        info "Restored session logs"
    fi

    rm -rf "$BACKUP_DIR"
fi

# ─── Summary ────────────────────────────────────────────────────────────────────

printf "\n${GREEN}${BOLD}✓ Ralph Ultra uninstalled successfully.${NC}\n\n"
echo "  You may also want to remove these from your shell profile:"
echo "    export RALPH_ULTRA_HOME=..."
echo "    export PATH=.../.local/bin:..."
echo ""
