# Ralph Ultra Skills Reference

Skills are modular, reusable capabilities that extend Ralph Ultra's core functionality. Each skill is a self-contained program that solves a specific development challenge.

---

## Skill Contract

Every skill must implement the following interface:

### Required Files

```
skills/
└── my-skill/
    ├── SKILL.md          # Human-readable documentation
    ├── skill.json        # Machine-readable metadata
    ├── bin/
    │   └── run.sh        # Skill execution script
    └── prompts/
        └── main.md       # Claude-specific instructions
```

### skill.json Schema

```json
{
  "name": "my-skill",
  "version": "1.0.0",
  "description": "Brief description of what this skill does",
  "author": "Your Name",
  "dependencies": {
    "system": ["jq", "git"],
    "npm": ["prettier"],
    "python": ["ruff"]
  },
  "outputs": {
    "type": "json",
    "schema": {
      "status": "success | failure",
      "data": "object",
      "message": "string"
    }
  },
  "config": {
    "timeout": 60,
    "requires_network": false,
    "requires_git": true
  }
}
```

### Execution Contract

Skills are invoked via:

```bash
ralph skill run <skill-name> [--arg key=value]
```

**Expected Behavior**:
1. **Input**: Skills receive arguments as environment variables (`RALPH_ARG_KEY=value`)
2. **Output**: Skills MUST output valid JSON to stdout
3. **Errors**: Non-zero exit codes indicate failure
4. **Side Effects**: Skills MAY modify files, but MUST document this in `SKILL.md`

---

## Core Skills (Built-in)

### 1. deep-codebase-navigator

**Purpose**: Combat context window overflow by creating a semantic index of large codebases.

**When to Use**:
- Codebases with 50+ files or 10,000+ lines
- Monorepos or enterprise projects
- When Claude reports "losing context"

**Output**:
```json
{
  "status": "success",
  "data": {
    "index_path": ".ralph/codebase_index.json",
    "files_indexed": 127,
    "total_exports": 543
  }
}
```

**Usage**:
```bash
ralph skill run deep-codebase-navigator
```

---

### 2. flaky-test-detector

**Purpose**: Identify and quarantine non-deterministic tests.

**When to Use**:
- Tests pass locally but fail in CI
- Intermittent test failures
- Before deploying to production

**Output**:
```json
{
  "status": "success",
  "data": {
    "flaky_tests": [
      {
        "file": "tests/api_test.py",
        "test": "test_concurrent_requests",
        "flakiness_score": 0.72,
        "reason": "Race condition detected"
      }
    ]
  }
}
```

**Usage**:
```bash
ralph skill run flaky-test-detector --runs 10
```

---

### 3. mcp-tool-manager

**Purpose**: Switch between live and mocked external APIs for testing.

**When to Use**:
- Developing against third-party APIs
- Running tests without network access
- Rate-limited external services

**Output**:
```json
{
  "status": "success",
  "data": {
    "mode": "mock",
    "mocked_endpoints": [
      "https://api.stripe.com/v1/charges",
      "https://api.openai.com/v1/chat/completions"
    ]
  }
}
```

**Usage**:
```bash
ralph skill run mcp-tool-manager --mode mock
```

---

### 4. requirement-analyzer

**Purpose**: Identify ambiguous, conflicting, or incomplete requirements in `prd.json`.

**When to Use**:
- Before starting a new feature
- When acceptance criteria are unclear
- When multiple stories have circular dependencies

**Output**:
```json
{
  "status": "success",
  "data": {
    "ambiguous_criteria": [
      {
        "story": "US-005",
        "criterion": "The dashboard should look good",
        "issue": "Subjective, not verifiable"
      }
    ],
    "circular_dependencies": [],
    "missing_dependencies": [
      {
        "story": "US-010",
        "missing": ["US-008"]
      }
    ]
  }
}
```

**Usage**:
```bash
ralph skill run requirement-analyzer
```

---

### 5. environment-doctor

**Purpose**: Ensure a consistent and healthy development environment.

**When to Use**:
- First run on a new machine
- After system updates
- When dependencies are out of sync

**Output**:
```json
{
  "status": "success",
  "data": {
    "checks": [
      {"name": "Node.js version", "status": "ok", "version": "20.10.0"},
      {"name": "npm dependencies", "status": "ok", "mismatches": 0},
      {"name": ".env file", "status": "warning", "missing_vars": ["API_KEY"]}
    ]
  }
}
```

**Usage**:
```bash
ralph skill run environment-doctor
```

---

### 6. git-conflict-resolver

**Purpose**: Autonomously resolve most git merge conflicts.

**When to Use**:
- Merging long-running feature branches
- Rebasing on main after team updates
- Automated conflict resolution in CI

**Output**:
```json
{
  "status": "success",
  "data": {
    "conflicts_resolved": 3,
    "conflicts_remaining": 1,
    "files_modified": ["src/app.ts", "package.json"]
  }
}
```

**Usage**:
```bash
ralph skill run git-conflict-resolver --strategy ours
```

---

### 7. performance-guardian

**Purpose**: Add a performance verification gate to prevent regressions.

**When to Use**:
- Before merging performance-critical code
- Continuous monitoring in CI
- When optimizing hot paths

**Output**:
```json
{
  "status": "success",
  "data": {
    "regressions": [
      {
        "metric": "API response time",
        "baseline": "120ms",
        "current": "450ms",
        "change": "+275%"
      }
    ]
  }
}
```

**Usage**:
```bash
ralph skill run performance-guardian --baseline .ralph/perf_baseline.json
```

---

### 8. security-auditor

**Purpose**: Dedicated security scanning gate for vulnerabilities.

**When to Use**:
- Before every commit (automated)
- Before deploying to production
- After adding new dependencies

**Output**:
```json
{
  "status": "failure",
  "data": {
    "vulnerabilities": [
      {
        "severity": "HIGH",
        "package": "lodash",
        "version": "4.17.19",
        "cve": "CVE-2020-8203",
        "fix": "Upgrade to 4.17.21"
      }
    ]
  }
}
```

**Usage**:
```bash
ralph skill run security-auditor
```

---

### 9. schema-migration-governor

**Purpose**: Safely manage database schema migrations.

**When to Use**:
- Before running database migrations
- When schema changes affect multiple services
- Rolling back failed migrations

**Output**:
```json
{
  "status": "success",
  "data": {
    "migration": "20240131_add_priority_field",
    "status": "applied",
    "rollback_available": true
  }
}
```

**Usage**:
```bash
ralph skill run schema-migration-governor --check
```

---

### 10. multi-service-orchestrator

**Purpose**: Coordinate work across multiple services in a microservices architecture.

**When to Use**:
- Monorepo with multiple backend services
- Frontend + backend changes in one story
- Distributed system updates

**Output**:
```json
{
  "status": "success",
  "data": {
    "services_updated": ["api-gateway", "auth-service", "notification-service"],
    "coordination_plan": [
      "1. Deploy auth-service first",
      "2. Wait for health checks",
      "3. Deploy api-gateway",
      "4. Deploy notification-service"
    ]
  }
}
```

**Usage**:
```bash
ralph skill run multi-service-orchestrator --services api,auth,notifications
```

---

## Command Skills (CLI Extensions)

These skills extend the `ralph` CLI with new subcommands.

### 11. ralph-init

**Purpose**: Initialize a new project with Ralph Ultra.

**Usage**:
```bash
ralph init my-project --template nextjs
```

**Templates Available**:
- `nextjs` - Next.js 14+ with App Router
- `python` - Python 3.11+ with FastAPI
- `node` - Node.js 20+ with Express
- `flutter` - Flutter 3.x mobile app
- `default` - Generic template for any stack

---

### 12. ralph-fix

**Purpose**: Add Ralph Ultra to an existing project.

**Usage**:
```bash
ralph fix --analyze
```

**Output**: Generates `.ralph/analysis_report.md` with codebase insights.

---

### 13. ralph-run

**Purpose**: Run the autonomous development loop.

**Usage**:
```bash
ralph run [n]           # Run n iterations (default 20)
ralph run --continuous  # Run until all stories complete
```

---

### 14. ralph-status

**Purpose**: Show current PRD status and progress.

**Usage**:
```bash
ralph status
```

**Output**:
```
Ralph Ultra Status Report
─────────────────────────
Project: my-nextjs-app
Security Mode: standard
Stories: 3/10 complete (30%)
Current Story: US-004 (in-progress)
Last Updated: 2 minutes ago
```

---

### 15. ralph-prd

**Purpose**: Interactive wizard to generate `prd.json`.

**Usage**:
```bash
ralph prd
```

**Features**:
- Guided story creation
- Automatic dependency detection
- Validation against prd-schema.json

---

### 16. ralph-verify

**Purpose**: Manually run verification gates.

**Usage**:
```bash
ralph verify           # Run all gates
ralph verify --gate 3  # Run only gate 3 (tests)
```

---

### 17. ralph-deploy

**Purpose**: Deploy the application with safety checks.

**Usage**:
```bash
ralph deploy --env production
```

**Safeguards**:
- All verification gates must pass
- Security audit required
- Human approval for production deployments

---

### 18. ralph-dashboard

**Purpose**: Launch a web UI to monitor Ralph Ultra.

**Usage**:
```bash
ralph dashboard
```

**Features**:
- Real-time progress tracking
- Git history visualization
- Test result summaries

---

### 19. ralph-security-audit

**Purpose**: Run a comprehensive security scan.

**Usage**:
```bash
ralph security-audit --report pdf
```

---

### 20. ralph-skill

**Purpose**: Manage custom skills.

**Usage**:
```bash
ralph skill list                    # List all skills
ralph skill create my-custom-skill  # Create a new skill
ralph skill validate my-skill       # Validate skill contract
```

---

## Creating Custom Skills

### Step 1: Generate Skill Scaffold

```bash
ralph skill create my-custom-skill
```

This creates:
```
skills/my-custom-skill/
├── SKILL.md
├── skill.json
├── bin/
│   └── run.sh
└── prompts/
    └── main.md
```

### Step 2: Implement the Skill

Edit `bin/run.sh`:
```bash
#!/bin/bash
set -e

# Read arguments from environment
ARG_VALUE="${RALPH_ARG_KEY}"

# Perform your logic here
result=$(your-command --arg "$ARG_VALUE")

# Output JSON
echo "{
  \"status\": \"success\",
  \"data\": {
    \"result\": \"$result\"
  }
}"
```

### Step 3: Add Claude Instructions

Edit `prompts/main.md`:
```markdown
# Skill: my-custom-skill

You are a specialized agent for handling [specific task].

## When to Use This Skill
- [Condition 1]
- [Condition 2]

## How to Use
1. Step 1
2. Step 2
3. Step 3

## Expected Output
This skill outputs a JSON object with:
- status: success or failure
- data: [description of data structure]
```

### Step 4: Validate and Test

```bash
ralph skill validate my-custom-skill
ralph skill run my-custom-skill --arg key=value
```

---

## Skill Integration with Loop Engine

Skills are automatically invoked by the Ralph Ultra loop engine when:

1. **Verification gates fail**: e.g., `flaky-test-detector` on repeated test failures
2. **PRD analysis**: `requirement-analyzer` before starting a new story
3. **Environment issues**: `environment-doctor` on dependency mismatches
4. **Manual invocation**: Via `ralph skill run`

### Skill Caching

Skills can cache results for performance:

```json
{
  "config": {
    "cache_duration": 3600,
    "cache_key": "codebase_hash"
  }
}
```

The loop engine will reuse cached results if the codebase hasn't changed.

---

## Skill Output Schema

All skills MUST output JSON matching this schema:

```json
{
  "status": "success" | "failure" | "warning",
  "data": {
    // Skill-specific data
  },
  "message": "Human-readable message",
  "metadata": {
    "execution_time_ms": 1234,
    "skill_version": "1.0.0"
  }
}
```

---

## Frequently Asked Questions

### Q: Can skills modify files?

**A**: Yes, but they MUST document this in `SKILL.md` and respect the active security mode.

### Q: Can skills call other skills?

**A**: Yes, via `ralph skill run other-skill` within your skill's `run.sh`.

### Q: How do I share skills across projects?

**A**: Publish your skill to the Ralph Ultra Skill Registry:
```bash
ralph skill publish my-skill
```

Then install it in other projects:
```bash
ralph skill install community/my-skill
```

### Q: What languages can skills be written in?

**A**: Any language that can output JSON to stdout. Common choices:
- Bash (simplest)
- Python (most powerful)
- Node.js (for npm ecosystem integration)

---

**Last Updated**: January 31, 2026
**Version**: Ralph Ultra 1.0
