#!/bin/bash
# Logs a summary when Claude Code stops

INPUT=$(cat)
TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")

# Append to progress log
echo "[$TIMESTAMP] Session stopped" >> progress.txt
echo "$INPUT" | jq -r ".stop_reason // \"unknown\"" >> progress.txt
echo "---" >> progress.txt

exit 0
