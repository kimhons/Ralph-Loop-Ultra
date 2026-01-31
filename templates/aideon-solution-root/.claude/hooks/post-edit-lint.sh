#!/bin/bash
# Runs linting after file edits

INPUT=$(cat)
FILE_PATH=$(echo "$INPUT" | jq -r ".tool_input.file_path // .tool_input.path")

# Determine the service from the file path
SERVICE=$(echo "$FILE_PATH" | grep -oP 'repos/[^/]+/[^/]+' | head -1)

if [ -n "$SERVICE" ] && [ -d "$SERVICE" ]; then
  cd "$SERVICE"
  
  # Run lint if package.json exists
  if [ -f "package.json" ]; then
    npm run lint --silent 2>&1 | head -20
  fi
fi

exit 0
