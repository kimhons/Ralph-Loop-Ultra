#!/bin/bash
# deep-codebase-navigator: run.sh

set -e

PROJECT_ROOT="$(pwd)"
INDEX_FILE=".ralph/codebase_index.json"
PROMPT_FILE="$(dirname "$0")/../prompts/indexer_prompt.md"

# Check if tree-sitter is installed
if ! command -v tree-sitter &> /dev/null
then
    echo "tree-sitter-cli is not installed. Please install it: npm install -g tree-sitter-cli"
    exit 1
fi

# Find all source files (configurable)
# For now, hardcoding common source extensions
SOURCE_FILES=$(find . -type f \( -name "*.js" -o -name "*.ts" -o -name "*.py" \) -not -path "./node_modules/*" -not -path "./.git/*")

# Create a temporary file for the sub-agent to process
TEMP_FILE_LIST=$(mktemp)
echo "$SOURCE_FILES" > "$TEMP_FILE_LIST"

# Invoke the CodeIndexer sub-agent
claude --print "$(cat "$PROMPT_FILE")" --file "$TEMP_FILE_LIST" > "$INDEX_FILE"

rm "$TEMP_FILE_LIST"

echo "Codebase index generated at $INDEX_FILE"
