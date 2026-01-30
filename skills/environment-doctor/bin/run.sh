#!/bin/bash
# environment-doctor: run.sh

set -e

LOCK_FILE=".ralph/environment.lock"

# --- Check 1: Environment Lock File ---
if [ ! -f "$LOCK_FILE" ]; then
    echo "Environment lock file not found. Creating..."
    # This is a simplified example. A real implementation would be more robust.
    # and handle different package managers.
    if [ -f "package-lock.json" ]; then
        echo "{
          \"node\": \"$(node -v)\",
          \"npm\": \"$(npm -v)\",
          \"dependencies_hash\": \"$(md5sum package-lock.json | cut -d' ' -f1)\"
        }" > "$LOCK_FILE"
    elif [ -f "requirements.txt" ]; then
        echo "{
          \"python\": \"$(python3 --version | cut -d' ' -f2)\",
          \"pip\": \"$(pip3 --version | cut -d' ' -f2)\",
          \"dependencies_hash\": \"$(md5sum requirements.txt | cut -d' ' -f1)\"
        }" > "$LOCK_FILE"
    fi
fi

# --- Check 2: Dependency Drift ---
if [ -f "package-lock.json" ]; then
    EXPECTED_HASH=$(jq -r '.dependencies_hash' "$LOCK_FILE")
    ACTUAL_HASH=$(md5sum package-lock.json | cut -d' ' -f1)
    if [ "$EXPECTED_HASH" != "$ACTUAL_HASH" ]; then
        echo "Dependency drift detected. Running 'npm install'..."
        npm install
        # Update the hash in the lock file
        jq --arg hash "$ACTUAL_HASH" '.dependencies_hash = $hash' "$LOCK_FILE" > "$LOCK_FILE.tmp" && mv "$LOCK_FILE.tmp" "$LOCK_FILE"
    fi
elif [ -f "requirements.txt" ]; then
    EXPECTED_HASH=$(jq -r '.dependencies_hash' "$LOCK_FILE")
    ACTUAL_HASH=$(md5sum requirements.txt | cut -d' ' -f1)
    if [ "$EXPECTED_HASH" != "$ACTUAL_HASH" ]; then
        echo "Dependency drift detected. Running 'pip install'..."
        pip install -r requirements.txt
        # Update the hash in the lock file
        jq --arg hash "$ACTUAL_HASH" '.dependencies_hash = $hash' "$LOCK_FILE" > "$LOCK_FILE.tmp" && mv "$LOCK_FILE.tmp" "$LOCK_FILE"
    fi
fi

# --- Check 3: Stale Build Artifacts ---
# This is highly project-specific. Example for a Next.js project.
if [ -d ".next" ] && [ -n "$(find .next -type f -cmin +60)" ]; then
    echo "Stale build artifacts detected. Running 'npm run build'..."
    npm run build
fi

echo "Environment check passed."
