#!/bin/bash
# git-conflict-resolver: run.sh

set -e

BRANCH_TO_MERGE=${1:-main}

echo "Attempting to merge from $BRANCH_TO_MERGE..."
git fetch origin "$BRANCH_TO_MERGE"

if git merge "origin/$BRANCH_TO_MERGE"; then
    echo "Merge successful. No conflicts."
    exit 0
fi

echo "Merge conflicts detected. Invoking resolver sub-agent..."

PROMPT_FILE="$(dirname "$0")/../prompts/resolver_prompt.md"
CONFLICTED_FILES=$(git diff --name-only --diff-filter=U)

for FILE in $CONFLICTED_FILES; do
    echo "Resolving conflict in $FILE..."
    
    RESOLVED_CONTENT=$(claude --print "$(cat "$PROMPT_FILE")" --file "$FILE")
    
    if [[ "$RESOLVED_CONTENT" == "ESCALATE"* ]]; then
        echo "Conflict in $FILE is too complex to resolve automatically. Escalating."
        git merge --abort
        # Here you would update prd.json to block the story
        exit 1
    fi
    
    echo "$RESOLVED_CONTENT" > "$FILE"
    git add "$FILE"
    echo "Conflict in $FILE resolved."
done

# Finalize the merge commit
git commit --no-edit

echo "All merge conflicts resolved and committed."
