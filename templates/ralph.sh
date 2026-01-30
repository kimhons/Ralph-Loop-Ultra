#!/bin/bash
# =============================================================================
# Enhanced Ralph v3.0 - Anthropic-Aligned Autonomous Agent Loop
# =============================================================================
# Usage: ./ralph.sh [--tool amp|claude] [--max-iterations N]
#
# This script orchestrates the autonomous development loop. It invokes the
# AI agent repeatedly until all user stories in prd.json are complete.
#
# SAFEGUARDS:
# 1. MAX_ITERATIONS: A global limit on the number of loop iterations.
# 2. Blocked Story Detection: Reports "blocked" stories at the end.
# 3. Skill Integration: Invokes skills for pre-flight checks and verification.
# =============================================================================

set -e

# --- Configuration ---
TOOL="claude"
MAX_ITERATIONS=20

# --- Path Setup ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRD_FILE="prd.json"
PROGRESS_FILE="progress.txt"
ARCHIVE_DIR="archive"
LAST_BRANCH_FILE=".last-branch"
PROMPT_FILE="$SCRIPT_DIR/enhanced_prompt.md"
SKILLS_DIR="$SCRIPT_DIR/../skills"

# --- Argument Parsing ---
while [[ $# -gt 0 ]]; do
  case $1 in
    --tool)
      TOOL="$2"
      shift 2
      ;;
    --tool=*)
      TOOL="${1#*=}"
      shift
      ;;
    --max-iterations)
      MAX_ITERATIONS="$2"
      shift 2
      ;;
    *)
      if [[ "$1" =~ ^[0-9]+$ ]]; then
        MAX_ITERATIONS="$1"
      fi
      shift
      ;;
  esac
done

# --- Validation ---
if [[ "$TOOL" != "amp" && "$TOOL" != "claude" ]]; then
  echo "Error: Invalid tool '$TOOL'. Must be 'amp' or 'claude'."
  exit 1
fi

# --- Archive Previous Run (if branch changed) ---
if [ -f "$PRD_FILE" ] && [ -f "$LAST_BRANCH_FILE" ]; then
  CURRENT_BRANCH=$(jq -r '.branchName // empty' "$PRD_FILE" 2>/dev/null || echo "")
  LAST_BRANCH=$(cat "$LAST_BRANCH_FILE" 2>/dev/null || echo "")
  
  if [ -n "$CURRENT_BRANCH" ] && [ -n "$LAST_BRANCH" ] && [ "$CURRENT_BRANCH" != "$LAST_BRANCH" ]; then
    DATE=$(date +%Y-%m-%d)
    FOLDER_NAME=$(echo "$LAST_BRANCH" | sed 's|^ralph/||')
    ARCHIVE_FOLDER="$ARCHIVE_DIR/$DATE-$FOLDER_NAME"
    
    echo "Archiving previous run: $LAST_BRANCH"
    mkdir -p "$ARCHIVE_FOLDER"
    [ -f "$PRD_FILE" ] && cp "$PRD_FILE" "$ARCHIVE_FOLDER/"
    [ -f "$PROGRESS_FILE" ] && cp "$PROGRESS_FILE" "$ARCHIVE_FOLDER/"
    echo "   Archived to: $ARCHIVE_FOLDER"
    
    echo "# Ralph Progress Log" > "$PROGRESS_FILE"
    echo "Started: $(date)" >> "$PROGRESS_FILE"
    echo "---" >> "$PROGRESS_FILE"
  fi
fi

# --- Track Current Branch ---
if [ -f "$PRD_FILE" ]; then
  CURRENT_BRANCH=$(jq -r '.branchName // empty' "$PRD_FILE" 2>/dev/null || echo "")
  if [ -n "$CURRENT_BRANCH" ]; then
    echo "$CURRENT_BRANCH" > "$LAST_BRANCH_FILE"
  fi
fi

# --- Initialize Progress File ---
if [ ! -f "$PROGRESS_FILE" ]; then
  echo "# Ralph Progress Log" > "$PROGRESS_FILE"
  echo "Started: $(date)" >> "$PROGRESS_FILE"
  echo "---" >> "$PROGRESS_FILE"
fi

# =============================================================================
# PRE-FLIGHT CHECKS (Skills Integration)
# =============================================================================
echo "Running pre-flight checks..."

# 1. Environment Doctor
if [ -f "$SKILLS_DIR/environment-doctor/bin/run.sh" ]; then
    echo "  - Invoking environment-doctor skill..."
    bash "$SKILLS_DIR/environment-doctor/bin/run.sh" || echo "    (non-fatal warning)"
fi

# 2. Codebase Navigator (regenerate index)
if [ -f "$SKILLS_DIR/deep-codebase-navigator/bin/run.sh" ]; then
    echo "  - Invoking deep-codebase-navigator skill..."
    bash "$SKILLS_DIR/deep-codebase-navigator/bin/run.sh" || echo "    (non-fatal warning)"
fi

echo "Pre-flight checks complete."

# =============================================================================
# MAIN LOOP
# =============================================================================
echo ""
echo "Starting Enhanced Ralph v3.0 - Tool: $TOOL - Max iterations: $MAX_ITERATIONS"
echo "Safeguards: Global iteration limit, Blocked story detection, Skill integration"

for i in $(seq 1 $MAX_ITERATIONS); do
  echo ""
  echo "==============================================================="
  echo "  Ralph Iteration $i of $MAX_ITERATIONS ($TOOL)"
  echo "==============================================================="

  # --- Construct the Full Prompt ---
  TEMP_PROMPT=$(mktemp)
  if [ -f "$PROMPT_FILE" ]; then
    cat "$PROMPT_FILE" > "$TEMP_PROMPT"
    echo -e "\n\n---\n\n" >> "$TEMP_PROMPT"
  fi
  if [ -f "CLAUDE.md" ]; then
    cat "CLAUDE.md" >> "$TEMP_PROMPT"
  fi

  # --- Run the AI Agent ---
  if [[ "$TOOL" == "amp" ]]; then
    OUTPUT=$(cat "$TEMP_PROMPT" | amp --dangerously-allow-all 2>&1 | tee /dev/stderr) || true
  else
    OUTPUT=$(claude --dangerously-skip-permissions --print < "$TEMP_PROMPT" 2>&1 | tee /dev/stderr) || true
  fi
  
  rm "$TEMP_PROMPT"

  # --- Check for Completion Signal ---
  if echo "$OUTPUT" | grep -q "<promise>COMPLETE</promise>"; then
    echo ""
    echo "==============================================================="
    echo "  Ralph completed all tasks!"
    echo "  Finished at iteration $i of $MAX_ITERATIONS"
    echo "==============================================================="
    exit 0
  fi
  
  echo "Iteration $i complete. Continuing..."
  sleep 2
done

# =============================================================================
# END OF LOOP - Report Status
# =============================================================================
echo ""
echo "==============================================================="
echo "  Ralph reached max iterations ($MAX_ITERATIONS)"
echo "==============================================================="

if [ -f "$PRD_FILE" ]; then
  BLOCKED_COUNT=$(jq '[.userStories[] | select(.passes == "blocked" or .passes == "blocked-requirement" or .passes == "blocked-merge" or .passes == "blocked-migration")] | length' "$PRD_FILE" 2>/dev/null || echo "0")
  INCOMPLETE_COUNT=$(jq '[.userStories[] | select(.passes == false)] | length' "$PRD_FILE" 2>/dev/null || echo "0")
  COMPLETE_COUNT=$(jq '[.userStories[] | select(.passes == true)] | length' "$PRD_FILE" 2>/dev/null || echo "0")

  echo ""
  echo "Summary:"
  echo "  - Complete:   $COMPLETE_COUNT"
  echo "  - Incomplete: $INCOMPLETE_COUNT"
  echo "  - Blocked:    $BLOCKED_COUNT"
  
  if [ "$BLOCKED_COUNT" -gt 0 ]; then
    echo ""
    echo "WARNING: The following stories are BLOCKED and require human intervention:"
    jq -r '.userStories[] | select(.passes == "blocked" or .passes == "blocked-requirement" or .passes == "blocked-merge" or .passes == "blocked-migration") | "  - \(.id): \(.title) [\(.passes)]"' "$PRD_FILE"
  fi
  
  if [ "$INCOMPLETE_COUNT" -gt 0 ]; then
    echo ""
    echo "INFO: The following stories are still incomplete:"
    jq -r '.userStories[] | select(.passes == false) | "  - \(.id): \(.title)"' "$PRD_FILE"
  fi
fi

echo ""
echo "Check $PROGRESS_FILE for full status and history."
exit 1
