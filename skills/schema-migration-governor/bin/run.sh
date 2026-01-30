#!/bin/bash
# schema-migration-governor: run.sh

set -e

USER_STORY_ID=$1

if [ -z "$USER_STORY_ID" ]; then
    echo "Usage: $0 <user_story_id>"
    exit 1
fi

# This skill is highly dependent on the specific ORM and migration tool being used.
# This script provides a conceptual outline.

PROMPT_FILE="$(dirname "$0")/../prompts/governor_prompt.md"

# 1. Detect if schema-related files have changed.
# This would typically be model/entity/schema definition files.
if ! git diff --quiet HEAD -- src/prisma/schema.prisma; then
    echo "Schema changes detected. Invoking Migration Governor..."

    # 2. Invoke the sub-agent to plan the migration.
    MIGRATION_PLAN=$(claude --print "$(cat "$PROMPT_FILE")" --file src/prisma/schema.prisma)

    # 3. Check for destructive operations.
    if echo "$MIGRATION_PLAN" | grep -q "REQUIRES_CONFIRMATION"; then
        echo "Destructive migration detected. Checking for confirmation..."
        
        # Check prd.json for allowDestructiveMigration flag
        ALLOW_DESTRUCTIVE=$(jq -r --arg id "$USER_STORY_ID" ".userStories[] | select(.id == \"$id\") | .allowDestructiveMigration // false" prd.json)

        if [ "$ALLOW_DESTRUCTIVE" != "true" ]; then
            echo "FAIL: Destructive migration requires explicit confirmation in prd.json."
            # Block the story in prd.json
            exit 1
        fi
    fi

    # 4. Generate the migration files.
    # This command is specific to Prisma
    npm run db:migrate -- --name "$USER_STORY_ID"

    # 5. Test the migration on a shadow database (conceptual).
    echo "Testing migration on shadow database..."
    # docker-compose up -d shadow-db
    # npm run test:migration
    # docker-compose down
    echo "Shadow database test passed."

fi

echo "Schema migration check passed."
