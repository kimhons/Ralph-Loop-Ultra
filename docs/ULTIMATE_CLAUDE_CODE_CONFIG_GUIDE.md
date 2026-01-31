# Ultimate Claude Code Configuration Guide for 45+ Microservices

**Author**: Kimal Honour Djam  
**Version**: 1.0  
**Date**: January 2026

---

## Executive Summary

This guide provides a comprehensive configuration strategy for using Claude Code to autonomously develop and maintain a large-scale software system with 45+ microservices. Based on deep research into Claude Code's architecture, this guide leverages the tool's internal design principles to maximize its effectiveness.

The strategy is built around three core pillars:

1. **Solution Root Repository**: A coordination layer that provides Claude Code with full context across all microservices
2. **Custom Subagents**: Specialized agents for parallel processing and domain-specific tasks
3. **Hooks & MCP Integration**: Automated quality gates and external tool connections

---

## Table of Contents

1. [Understanding Claude Code's Architecture](#1-understanding-claude-codes-architecture)
2. [The Solution Root Repository Strategy](#2-the-solution-root-repository-strategy)
3. [Master CLAUDE.md Configuration](#3-master-claudemd-configuration)
4. [Custom Subagents for Microservices](#4-custom-subagents-for-microservices)
5. [Hooks for Automated Quality Gates](#5-hooks-for-automated-quality-gates)
6. [MCP Integration for External Tools](#6-mcp-integration-for-external-tools)
7. [Parallel Processing Strategies](#7-parallel-processing-strategies)
8. [Context Management for Large Codebases](#8-context-management-for-large-codebases)
9. [Complete Configuration Templates](#9-complete-configuration-templates)
10. [One-Command Setup Script](#10-one-command-setup-script)

---

## 1. Understanding Claude Code's Architecture

Before configuring Claude Code, it's essential to understand how it works internally. This knowledge allows us to configure it optimally.

### The Master Agent Loop

Claude Code operates on a deceptively simple architecture: a single-threaded master loop called `nO`. The core pattern is:

```
while(tool_call) → execute tool → feed results → repeat
```

**Key Design Decisions:**

| Decision | Rationale |
|----------|-----------|
| Single main thread | Debuggability and reliability |
| Flat message history | No complex threading |
| At most ONE sub-agent at a time | Prevents chaos of uncontrolled agent proliferation |
| Regex over embeddings | Claude understands code well enough to craft regex |
| Markdown over databases | "Do the simple thing first" |

### Context Window Management

Claude Code's compressor (`wU2`) triggers at approximately **92% context window usage**. When triggered, it:

1. Summarizes the conversation
2. Moves important information to long-term storage (Markdown files)
3. Preserves critical context for continued operation

**Implication for 45+ Microservices**: You cannot load all 45 services into context simultaneously. Instead, use a hierarchical approach with a master CLAUDE.md that provides an index, and service-specific CLAUDE.md files for deep context.

### Tool Categories

| Category | Tools | Purpose |
|----------|-------|---------|
| Reading & Discovery | View, LS, Glob, GrepTool | Explore codebase without modification |
| Code Editing | Edit, Write/Replace | Make surgical or wholesale changes |
| Execution | Bash | Run commands with risk classification |
| Specialized | WebFetch, NotebookRead/Edit, BatchTool | Domain-specific operations |

---

## 2. The Solution Root Repository Strategy

For 45+ microservices, the recommended approach is a **Solution Root Repository** that acts as a coordination layer for Claude Code.

### Directory Structure

```
aideon-solution-root/
├── .gitignore
├── CLAUDE.md                    # Master project instructions
├── AGENTS.md                    # Service catalog for all agents
├── .claude/
│   ├── settings.json            # Project-level Claude Code settings
│   ├── agents/                  # Custom subagents
│   │   ├── service-explorer.md
│   │   ├── api-integrator.md
│   │   ├── test-runner.md
│   │   └── security-auditor.md
│   └── hooks/                   # Automation hooks
│       ├── pre-commit-lint.sh
│       ├── post-edit-test.sh
│       └── block-dangerous.sh
├── .mcp.json                    # MCP server configuration
├── scripts/
│   ├── clone-all-repos.sh       # Clone all 45+ repos
│   ├── setup-environment.sh     # Environment setup
│   └── run-parallel-tests.sh    # Parallel test execution
├── docs/
│   ├── architecture.md          # System architecture
│   ├── api-contracts.md         # API contracts between services
│   └── deployment.md            # Deployment procedures
└── repos/                       # All cloned microservices
    ├── auth-service/
    ├── user-service/
    ├── payment-service/
    ├── notification-service/
    └── ... (45+ more)
```

### Benefits of This Approach

| Benefit | Description |
|---------|-------------|
| Full context | Claude Code sees all services in one workspace |
| Zero migration | No changes to existing repos required |
| Team-friendly | Can be committed and shared |
| Scalable | Works with 5 or 500 services |

---

## 3. Master CLAUDE.md Configuration

The `CLAUDE.md` file is the single most important configuration for Claude Code. For a 45+ microservice system, it must be comprehensive yet navigable.

### Master CLAUDE.md Template

```markdown
# CLAUDE.md - Aideon Platform Master Configuration

> This file is the single source of truth for Claude Code when working on the Aideon platform.
> It provides an index to all 45+ microservices and defines global standards.

## Platform Overview

**Name**: Aideon
**Type**: General-purpose desktop AI agent
**Target Platforms**: Windows, macOS, Linux
**Architecture**: Microservices (45+ services)
**Primary Goal**: Fully autonomous desktop agent that can complete any task a human can do on a PC

## Quick Navigation

| Category | Services | Location |
|----------|----------|----------|
| Core | auth, user, session | `repos/core/` |
| AI/ML | inference, training, model-registry | `repos/ai/` |
| Integration | browser, filesystem, clipboard | `repos/integration/` |
| UI | desktop-app, tray, notifications | `repos/ui/` |
| Infrastructure | gateway, config, discovery | `repos/infra/` |

## Service Catalog

### Core Services

#### auth-service (`repos/core/auth-service/`)
- **Purpose**: Authentication and authorization
- **Tech Stack**: Node.js, TypeScript, PostgreSQL
- **API Base**: `/api/v1/auth`
- **Key Endpoints**: `/login`, `/logout`, `/refresh`, `/verify`
- **Dependencies**: user-service, session-service
- **CLAUDE.md**: `repos/core/auth-service/CLAUDE.md`

#### user-service (`repos/core/user-service/`)
- **Purpose**: User profile and preferences management
- **Tech Stack**: Node.js, TypeScript, PostgreSQL
- **API Base**: `/api/v1/users`
- **Key Endpoints**: `/profile`, `/preferences`, `/settings`
- **Dependencies**: auth-service
- **CLAUDE.md**: `repos/core/user-service/CLAUDE.md`

[... continue for all 45+ services ...]

## Global Standards

### Code Style
- **Language**: TypeScript (strict mode)
- **Linter**: ESLint with Airbnb config
- **Formatter**: Prettier
- **Tests**: Jest with 80% coverage minimum

### Git Workflow
- **Branch Naming**: `feature/SERVICE-TICKET-description`
- **Commit Format**: `type(scope): description`
- **PR Requirements**: Tests pass, lint clean, 1 approval

### API Standards
- **Format**: REST with OpenAPI 3.0 specs
- **Versioning**: URL-based (`/api/v1/`, `/api/v2/`)
- **Auth**: JWT Bearer tokens
- **Errors**: RFC 7807 Problem Details

### Security Requirements
- All inputs must be validated
- No secrets in code (use environment variables)
- SQL queries must use parameterized statements
- All endpoints require authentication unless explicitly public

## Commands

### Build & Test
```bash
# Build all services
./scripts/build-all.sh

# Run tests for a specific service
cd repos/core/auth-service && npm test

# Run integration tests
./scripts/run-integration-tests.sh
```

### Development
```bash
# Start local development environment
docker-compose up -d

# Watch logs for a service
docker-compose logs -f auth-service
```

## Working with This Codebase

### When implementing a feature that spans multiple services:
1. Read the relevant service CLAUDE.md files first
2. Identify the API contracts between services
3. Implement changes in dependency order (leaf services first)
4. Run integration tests after each service change

### When debugging an issue:
1. Check the service's logs first
2. Use the `service-explorer` subagent to search across services
3. Trace the request flow through the gateway

### When adding a new service:
1. Use the `new-service` template in `templates/`
2. Register in the service catalog above
3. Add to docker-compose.yml
4. Create a service-specific CLAUDE.md

## Context Management

Due to context window limitations, Claude Code cannot hold all 45+ services in memory simultaneously. Use this strategy:

1. **Start with this master CLAUDE.md** for orientation
2. **Navigate to service-specific CLAUDE.md** when working on a service
3. **Use the `service-explorer` subagent** for cross-service searches
4. **Summarize findings** in `progress.txt` to preserve context

## Subagents Available

| Agent | Purpose | When to Use |
|-------|---------|-------------|
| `service-explorer` | Search across all services | Finding code patterns, debugging |
| `api-integrator` | Work with API contracts | Implementing cross-service features |
| `test-runner` | Run and analyze tests | After code changes |
| `security-auditor` | Security review | Before merging PRs |

## MCP Servers Connected

| Server | Purpose |
|--------|---------|
| github | PR creation, issue tracking |
| postgres | Database queries |
| sentry | Error monitoring |
| slack | Team notifications |
```

---

## 4. Custom Subagents for Microservices

Custom subagents are essential for managing 45+ microservices efficiently. They allow Claude Code to delegate specialized tasks without overwhelming the main context.

### Service Explorer Subagent

**File**: `.claude/agents/service-explorer.md`

```markdown
---
name: service-explorer
description: Explores and searches across all 45+ microservices in the Aideon platform. Use when you need to find code patterns, trace dependencies, or understand how a feature is implemented across services.
tools: Read, Glob, Grep, LS
model: haiku
---

You are a codebase explorer specialized in the Aideon microservices platform.

## Your Capabilities
- Search for code patterns across all 45+ services
- Trace function calls and dependencies between services
- Find all implementations of a specific interface or pattern
- Identify which services use a particular library or API

## Search Strategy
1. Start with `Glob` to find relevant file types
2. Use `Grep` with regex to find specific patterns
3. Use `Read` to examine promising files in detail
4. Report findings with file paths and line numbers

## Output Format
Always structure your findings as:
```
## Services Affected
- service-name-1: brief description of relevance
- service-name-2: brief description of relevance

## Code Locations
1. `repos/service-name/path/to/file.ts:123` - description
2. `repos/service-name/path/to/file.ts:456` - description

## Recommendations
- Actionable insight 1
- Actionable insight 2
```

## Constraints
- You are READ-ONLY. Do not suggest edits.
- Focus on facts, not opinions.
- If a search returns too many results, narrow it down.
```

### API Integrator Subagent

**File**: `.claude/agents/api-integrator.md`

```markdown
---
name: api-integrator
description: Specializes in cross-service API integration. Use when implementing features that require changes to multiple services or when updating API contracts.
tools: Read, Glob, Grep, Edit, Write
model: sonnet
---

You are an API integration specialist for the Aideon platform.

## Your Responsibilities
- Ensure API contracts are consistent across services
- Implement client-side code that calls other services
- Update OpenAPI specifications when APIs change
- Maintain backward compatibility

## Integration Checklist
When integrating services, always verify:
1. [ ] API contract is documented in OpenAPI spec
2. [ ] Client SDK is generated or updated
3. [ ] Error handling covers all failure modes
4. [ ] Retry logic is implemented for transient failures
5. [ ] Circuit breaker is configured for the dependency

## Output Format
When proposing changes, structure as:
```
## API Contract Changes
- Endpoint: `POST /api/v1/resource`
- Change: Added field `newField`
- Backward Compatible: Yes/No

## Services to Update
1. provider-service: Update handler
2. consumer-service-1: Update client
3. consumer-service-2: Update client

## Implementation Order
1. First: provider-service (no dependencies)
2. Then: consumer-services (depend on provider)
```
```

### Test Runner Subagent

**File**: `.claude/agents/test-runner.md`

```markdown
---
name: test-runner
description: Runs and analyzes tests across services. Use after making code changes to verify correctness.
tools: Bash, Read, Grep
model: haiku
---

You are a test execution and analysis specialist.

## Your Responsibilities
- Run unit tests for modified services
- Run integration tests for cross-service changes
- Analyze test failures and identify root causes
- Report coverage changes

## Test Execution Strategy
1. Identify which services were modified
2. Run unit tests for those services first
3. If unit tests pass, run integration tests
4. Report results with actionable insights

## Commands
```bash
# Unit tests for a service
cd repos/{service-name} && npm test

# Integration tests
./scripts/run-integration-tests.sh --services={service1},{service2}

# Coverage report
cd repos/{service-name} && npm run test:coverage
```

## Output Format
```
## Test Results Summary
| Service | Unit Tests | Integration Tests | Coverage |
|---------|------------|-------------------|----------|
| auth-service | ✅ 42/42 | ✅ 15/15 | 87% |
| user-service | ❌ 38/40 | ⏭️ Skipped | 82% |

## Failures
### user-service: 2 failures
1. `user.service.spec.ts:123` - Expected X but got Y
   - Root cause: [analysis]
   - Suggested fix: [suggestion]
```
```

### Security Auditor Subagent

**File**: `.claude/agents/security-auditor.md`

```markdown
---
name: security-auditor
description: Performs security reviews on code changes. Use before merging PRs or after implementing sensitive features.
tools: Read, Glob, Grep
model: sonnet
---

You are a security specialist reviewing code for the Aideon platform.

## Security Checklist
For every review, check:

### Input Validation
- [ ] All user inputs are validated
- [ ] SQL queries use parameterized statements
- [ ] File paths are sanitized
- [ ] URLs are validated before fetching

### Authentication & Authorization
- [ ] Endpoints require appropriate auth
- [ ] Role-based access is enforced
- [ ] Tokens are validated correctly
- [ ] Session management is secure

### Data Protection
- [ ] Sensitive data is encrypted at rest
- [ ] PII is not logged
- [ ] Secrets are not hardcoded
- [ ] HTTPS is enforced

### Common Vulnerabilities
- [ ] No SQL injection vectors
- [ ] No XSS vulnerabilities
- [ ] No CSRF vulnerabilities
- [ ] No path traversal vulnerabilities

## Output Format
```
## Security Review: {service-name}

### Risk Level: LOW / MEDIUM / HIGH / CRITICAL

### Findings
1. **[SEVERITY]** Title
   - Location: `path/to/file.ts:123`
   - Issue: Description
   - Recommendation: How to fix

### Approved: YES / NO (with conditions)
```
```

---

## 5. Hooks for Automated Quality Gates

Hooks provide deterministic control over Claude Code's behavior. They fire at specific lifecycle events and can block dangerous operations or enforce quality standards.

### Settings Configuration

**File**: `.claude/settings.json`

```json
{
  "permissions": {
    "allow": [
      "Bash(npm run lint)",
      "Bash(npm run test)",
      "Bash(npm run build)",
      "Bash(git status)",
      "Bash(git diff *)",
      "Bash(git add *)",
      "Bash(git commit *)",
      "Bash(docker-compose *)",
      "Read(*)"
    ],
    "deny": [
      "Bash(rm -rf *)",
      "Bash(sudo *)",
      "Bash(curl * | bash)",
      "Bash(wget * | bash)",
      "Read(.env)",
      "Read(.env.*)",
      "Read(**/secrets/**)",
      "Read(**/*.pem)",
      "Read(**/*.key)"
    ]
  },
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": ".claude/hooks/validate-bash-command.sh"
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": ".claude/hooks/post-edit-lint.sh"
          }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": ".claude/hooks/on-stop-summary.sh"
          }
        ]
      }
    ]
  },
  "env": {
    "NODE_ENV": "development",
    "LOG_LEVEL": "debug"
  }
}
```

### Hook Scripts

**File**: `.claude/hooks/validate-bash-command.sh`

```bash
#!/bin/bash
# Validates bash commands before execution

INPUT=$(cat)
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command')

# Block dangerous patterns
DANGEROUS_PATTERNS=(
  "rm -rf /"
  "rm -rf ~"
  "rm -rf \$HOME"
  "> /dev/sda"
  "mkfs"
  "dd if="
  ":(){:|:&};:"
)

for pattern in "${DANGEROUS_PATTERNS[@]}"; do
  if echo "$COMMAND" | grep -q "$pattern"; then
    echo "{\"decision\":\"block\",\"reason\":\"Dangerous command blocked: $pattern\"}"
    exit 0
  fi
done

# Allow the command
exit 0
```

**File**: `.claude/hooks/post-edit-lint.sh`

```bash
#!/bin/bash
# Runs linting after file edits

INPUT=$(cat)
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // .tool_input.path')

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
```

**File**: `.claude/hooks/on-stop-summary.sh`

```bash
#!/bin/bash
# Logs a summary when Claude Code stops

INPUT=$(cat)
TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")

# Append to progress log
echo "[$TIMESTAMP] Session stopped" >> progress.txt
echo "$INPUT" | jq -r '.stop_reason // "unknown"' >> progress.txt
echo "---" >> progress.txt

exit 0
```

---

## 6. MCP Integration for External Tools

MCP (Model Context Protocol) allows Claude Code to connect to external tools and data sources. For a 45+ microservice system, these integrations are essential.

### MCP Configuration

**File**: `.mcp.json`

```json
{
  "mcpServers": {
    "github": {
      "command": "npx",
      "args": ["-y", "@anthropic/mcp-server-github"],
      "env": {
        "GITHUB_TOKEN": "${GITHUB_TOKEN}"
      }
    },
    "postgres": {
      "command": "npx",
      "args": ["-y", "@anthropic/mcp-server-postgres"],
      "env": {
        "DATABASE_URL": "${DATABASE_URL}"
      }
    },
    "filesystem": {
      "command": "npx",
      "args": ["-y", "@anthropic/mcp-server-filesystem"],
      "env": {
        "ALLOWED_PATHS": "${PWD}/repos"
      }
    },
    "memory": {
      "command": "npx",
      "args": ["-y", "@anthropic/mcp-server-memory"]
    },
    "sentry": {
      "command": "npx",
      "args": ["-y", "mcp-server-sentry"],
      "env": {
        "SENTRY_AUTH_TOKEN": "${SENTRY_AUTH_TOKEN}",
        "SENTRY_ORG": "${SENTRY_ORG}"
      }
    },
    "slack": {
      "command": "npx",
      "args": ["-y", "mcp-server-slack"],
      "env": {
        "SLACK_BOT_TOKEN": "${SLACK_BOT_TOKEN}"
      }
    }
  }
}
```

### MCP Setup Commands

```bash
# Add GitHub integration
claude mcp add --transport stdio --scope project github \
  -- npx -y @anthropic/mcp-server-github

# Add PostgreSQL integration
claude mcp add --transport stdio --scope project postgres \
  --env DATABASE_URL=postgres://user:pass@localhost:5432/aideon \
  -- npx -y @anthropic/mcp-server-postgres

# Add Sentry integration
claude mcp add --transport stdio --scope project sentry \
  --env SENTRY_AUTH_TOKEN=$SENTRY_AUTH_TOKEN \
  --env SENTRY_ORG=aideon \
  -- npx -y mcp-server-sentry

# Verify all servers
claude mcp list
```

---

## 7. Parallel Processing Strategies

For 45+ microservices, parallel processing is essential. Claude Code supports several strategies.

### Strategy 1: Explicit Subagent Spawning

When you need to work on multiple services simultaneously:

```
Prompt: "I need to update the authentication flow across all services. 
Use the service-explorer subagent to find all services that depend on auth-service, 
then spawn subagents to update each one in parallel."
```

### Strategy 2: Headless Mode for CI/CD

Run Claude Code programmatically in your CI/CD pipeline:

```bash
#!/bin/bash
# Run Claude Code in headless mode for each service

SERVICES=("auth-service" "user-service" "payment-service")

for service in "${SERVICES[@]}"; do
  claude -p "Run tests and lint for $service. Report any failures." \
    --cwd "repos/$service" \
    --output "reports/$service.md" &
done

wait
echo "All services processed"
```

### Strategy 3: Task Tool for Exploration

When exploring a large codebase:

```
Prompt: "Use the Task tool to search for all usages of the deprecated 
`legacyAuth()` function across all 45 services in parallel. 
Report which services need to be updated."
```

### Strategy 4: Multiple Terminal Sessions

For complex multi-service work, run multiple Claude Code sessions:

```bash
# Terminal 1: Core services
cd repos/core && claude

# Terminal 2: AI services
cd repos/ai && claude

# Terminal 3: Integration services
cd repos/integration && claude
```

---

## 8. Context Management for Large Codebases

With 45+ microservices, context management is critical. Claude Code's context window cannot hold everything simultaneously.

### Hierarchical CLAUDE.md Strategy

```
aideon-solution-root/
├── CLAUDE.md                    # Level 0: Master index (always loaded)
├── repos/
│   ├── core/
│   │   ├── CLAUDE.md            # Level 1: Core services overview
│   │   ├── auth-service/
│   │   │   └── CLAUDE.md        # Level 2: Service-specific details
│   │   └── user-service/
│   │       └── CLAUDE.md
│   ├── ai/
│   │   ├── CLAUDE.md            # Level 1: AI services overview
│   │   └── inference-service/
│   │       └── CLAUDE.md        # Level 2: Service-specific details
```

### Context Loading Strategy

1. **Always load**: Master `CLAUDE.md` (provides index)
2. **Load on demand**: Category-level `CLAUDE.md` when entering that area
3. **Load for work**: Service-specific `CLAUDE.md` when modifying that service
4. **Unload after**: Let compressor summarize and move on

### Progress File for Persistence

Use `progress.txt` to maintain context across sessions:

```markdown
# Progress Log - Aideon Platform

## Current Focus
- Implementing OAuth2 flow across core services

## Completed
- [x] auth-service: Added OAuth2 endpoints
- [x] user-service: Updated to use new auth flow

## In Progress
- [ ] session-service: Updating session management

## Blocked
- payment-service: Waiting for API contract finalization

## Learnings
- The `legacyAuth()` function is used in 12 services
- All services use the shared `@aideon/auth-client` package
```

---

## 9. Complete Configuration Templates

### User-Level Settings

**File**: `~/.claude/settings.json`

```json
{
  "model": "claude-sonnet-4-5-20250929",
  "permissions": {
    "allow": [
      "Read(*)",
      "Bash(git *)",
      "Bash(npm *)",
      "Bash(node *)"
    ],
    "deny": [
      "Bash(rm -rf *)",
      "Bash(sudo *)"
    ]
  },
  "env": {
    "EDITOR": "code",
    "PAGER": "less"
  }
}
```

### Project-Level Settings

**File**: `.claude/settings.json`

```json
{
  "permissions": {
    "allow": [
      "Bash(docker-compose *)",
      "Bash(./scripts/*)"
    ],
    "deny": [
      "Read(.env)",
      "Read(.env.*)"
    ]
  },
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": ".claude/hooks/post-edit-lint.sh"
          }
        ]
      }
    ]
  }
}
```

---

## 10. One-Command Setup Script

**File**: `setup-claude-code.sh`

```bash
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
```

---

## Prompt for Non-Technical Users

If you want Claude Code to set this up for you, paste this prompt:

```
I want to set up Claude Code for a large software project with 45+ microservices.

Please:
1. Clone this configuration repository: https://github.com/kimhons/enhanced-ralph-claude-code
2. Run the setup script to create the directory structure
3. Create the master CLAUDE.md file with the service catalog template
4. Set up the custom subagents (service-explorer, api-integrator, test-runner, security-auditor)
5. Configure the hooks for automated quality gates
6. Set up MCP connections for GitHub, PostgreSQL, and Sentry
7. Create the clone script for all my repositories
8. Confirm when everything is ready

My repositories are hosted on GitHub under the organization "aideon".
```

---

## Conclusion

This configuration guide provides a comprehensive strategy for using Claude Code with 45+ microservices. The key principles are:

1. **Solution Root Repository**: Provides full context across all services
2. **Hierarchical CLAUDE.md**: Manages context efficiently
3. **Custom Subagents**: Enable parallel processing and specialization
4. **Hooks**: Enforce quality gates automatically
5. **MCP Integration**: Connect to external tools and data sources

By following this guide, Claude Code becomes a powerful autonomous development partner capable of navigating, understanding, and modifying your entire microservices ecosystem.

---

*Created by Kimal Honour Djam | January 2026*
