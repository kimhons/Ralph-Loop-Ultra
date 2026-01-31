#!/bin/bash
# Clone all Aideon microservices

REPOS=(
  "core/auth-service"
  "core/user-service"
  "core/session-service"
  # Add all 45+ repos here
)

for repo in "${REPOS[@]}"; do
  echo "Cloning $repo..."
  git clone "git@github.com:aideon/$repo.git" "repos/$repo"
done

echo "✅ All repos cloned!"
