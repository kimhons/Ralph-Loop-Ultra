#!/bin/bash
# requirement-analyzer: run.sh

set -e

USER_STORY_ID=$1

if [ -z "$USER_STORY_ID" ]; then
    echo "Usage: $0 <user_story_id>"
    exit 1
fi

PROMPT_FILE="$(dirname "$0")/../prompts/analyzer_prompt.md"
PRD_FILE="prd.json"
CODEBASE_INDEX=".ralph/codebase_index.json"

# Extract the user story
USER_STORY=$(jq --arg id "$USER_STORY_ID" '.userStories[] | select(.id == $id)' "$PRD_FILE")

# Invoke the RequirementAnalyst sub-agent
ANALYSIS_RESULT=$(claude --print "$(cat "$PROMPT_FILE")" \
    --data-json "{\"user_story\": $USER_STORY, \"codebase_index\": $(cat $CODEBASE_INDEX)}")

# Process the result
AMBIGUITY_SCORE=$(echo "$ANALYSIS_RESULT" | jq -r '.ambiguity_score')
CONFLICTS=$(echo "$ANALYSIS_RESULT" | jq -r '.conflicts_found')
QUESTIONS=$(echo "$ANALYSIS_RESULT" | jq -r '.clarifying_questions')

AMBIGUITY_THRESHOLD=$(grep -A1 "Ambiguity Threshold" CLAUDE.md | tail -n1 | cut -d":" -f2- | xargs || echo 6)

if [ "$AMBIGUITY_SCORE" -gt "$AMBIGUITY_THRESHOLD" ]; then
    echo "Requirement ambiguity score ($AMBIGUITY_SCORE) exceeds threshold ($AMBIGUITY_THRESHOLD). Blocking story."
    
    # Update prd.json to block the story
    UPDATED_PRD=$(jq --arg id "$USER_STORY_ID" --argjson questions "$QUESTIONS" \
        '(.userStories[] | select(.id == $id) | .passes) = "blocked-requirement" | 
         (.userStories[] | select(.id == $id) | .clarification_needed) = $questions' \
        "$PRD_FILE")
    
    echo "$UPDATED_PRD" > "$PRD_FILE"
    
    echo "Story $USER_STORY_ID has been blocked. Please provide clarification."
    exit 1
fi

echo "Requirement analysis passed."
