#!/bin/bash
# =============================================================================
# Aideon Platform - Claude Code Setup Script
# =============================================================================
# This script sets up Claude Code for optimal use with the Aideon platform's
# 45+ microservices architecture.
# =============================================================================

set -e

echo "🚀 Setting up Claude Code for Aideon Platform..."

# --- Step 1: Create directory structure ---
echo "📁 Creating directory structure..."
mkdir -p .claude/agents
mkdir -p .claude/hooks
mkdir -p scripts
mkdir -p docs
mkdir -p repos

# --- Step 2: Create master CLAUDE.md ---
echo "📝 Creating master CLAUDE.md..."
cat > CLAUDE.md << 'EOF'
# CLAUDE.md - Aideon Platform Master Configuration

[Insert the full CLAUDE.md content from Section 3]
EOF

# --- Step 3: Create subagents ---
echo "🤖 Creating custom subagents..."

cat > .claude/agents/service-explorer.md << 'EOF'
[Insert service-explorer.md content from Section 4]
EOF

cat > .claude/agents/api-integrator.md << 'EOF'
[Insert api-integrator.md content from Section 4]
EOF

cat > .claude/agents/test-runner.md << 'EOF'
[Insert test-runner.md content from Section 4]
EOF

cat > .claude/agents/security-auditor.md << 'EOF'
[Insert security-auditor.md content from Section 4]
EOF

# --- Step 4: Create settings.json ---
echo "⚙️ Creating settings.json..."
cat > .claude/settings.json << 'EOF'
[Insert settings.json content from Section 5]
EOF

# --- Step 5: Create hooks ---
echo "🪝 Creating hooks..."

cat > .claude/hooks/validate-bash-command.sh << 'EOF'
[Insert validate-bash-command.sh content from Section 5]
EOF

cat > .claude/hooks/post-edit-lint.sh << 'EOF'
[Insert post-edit-lint.sh content from Section 5]
EOF

chmod +x .claude/hooks/*.sh

# --- Step 6: Create MCP configuration ---
echo "🔌 Creating MCP configuration..."
cat > .mcp.json << 'EOF'
[Insert .mcp.json content from Section 6]
EOF

# --- Step 7: Create clone script ---
echo "📥 Creating repo clone script..."
cat > scripts/clone-all-repos.sh << 'EOF'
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
EOF
chmod +x scripts/clone-all-repos.sh

# --- Step 8: Create .gitignore ---
echo "📄 Creating .gitignore..."
cat > .gitignore << 'EOF'
# Cloned repositories
repos/*/

# Local settings
.claude/settings.local.json
CLAUDE.local.md

# Environment
.env
.env.*

# OS files
.DS_Store
Thumbs.db
EOF

# --- Step 9: Initialize progress file ---
echo "📊 Initializing progress.txt..."
cat > progress.txt << 'EOF'
# Progress Log - Aideon Platform

## Current Focus
- Initial setup

## Completed
- [x] Claude Code configuration created

## In Progress
- [ ] Clone all repositories
- [ ] Verify MCP connections

## Learnings
- (Add learnings as you work)
EOF

echo ""
echo "✅ Claude Code setup complete!"
echo ""
echo "Next steps:"
echo "1. Run './scripts/clone-all-repos.sh' to clone all repositories"
echo "2. Set environment variables for MCP servers (GITHUB_TOKEN, etc.)"
echo "3. Run 'claude mcp list' to verify MCP connections"
echo "4. Start Claude Code with 'claude' in this directory"
echo ""
echo "Happy coding! 🎉"
