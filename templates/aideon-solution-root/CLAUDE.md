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
