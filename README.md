# Enhanced Ralph for Claude Code v3.0

An advanced, Anthropic-aligned autonomous development system for Claude Code. This system enables fully autonomous, error-free, production-level app development for both new projects and fixing incomplete ones.

## Overview

Enhanced Ralph is a methodology and toolset that transforms Claude Code into a relentless, self-correcting development agent. It is based on the original "Ralph Wiggum" pattern by Geoffrey Huntley and incorporates best practices from Anthropic's engineering team for building effective AI agents.

The core philosophy is simple: **Plan → Implement → Verify → Learn → Repeat**.

## Key Features

| Feature | Description |
|---------|-------------|
| **Multi-Stage Verification Gates** | A sequential, fail-fast pipeline (Lint → Test → Security → Performance → Browser) ensures code quality. |
| **Self-Correction Loop** | When a gate fails, the agent autonomously debugs and fixes the issue. |
| **Infinite Loop Prevention** | A 3-attempt circuit breaker and global iteration limit prevent runaway execution. |
| **10 Advanced Skills** | Modular capabilities for handling complex edge cases like context overflow, flaky tests, and merge conflicts. |
| **Memory Architecture** | A three-tier system (`progress.txt`, `CLAUDE.md`, git history) ensures learnings persist across iterations. |

## Quick Start

### Installation

```bash
# Clone the repository
git clone https://github.com/kimhons/enhanced-ralph-claude-code.git

# Navigate to the directory
cd enhanced-ralph-claude-code

# Run the installer
sudo ./install.sh
```

### For New Projects

```bash
# Initialize a new project with the Next.js template
ralph init my-new-app --template nextjs

# Navigate to the project
cd my-new-app

# Start the autonomous development loop
ralph run
```

### For Existing Projects

```bash
# Navigate to your existing project
cd my-existing-app

# Initialize Ralph for fixing
ralph fix --analyze

# Start the autonomous development loop
ralph run
```

## System Architecture

The system consists of three main components:

1.  **Core Loop (`ralph.sh`)**: The main orchestration script that invokes the AI agent in a loop.
2.  **Agent Instructions (`enhanced_prompt.md`)**: The detailed prompt that guides the agent's behavior.
3.  **Skills (`/skills`)**: Modular capabilities that extend the agent's functionality.

### The 10 Skills

| Skill | Purpose |
|-------|---------|
| `deep-codebase-navigator` | Combat context window overflow with semantic indexing. |
| `flaky-test-detector` | Identify and quarantine non-deterministic tests. |
| `mcp-tool-manager` | Seamlessly switch between live and mocked external APIs. |
| `requirement-analyzer` | Proactively identify ambiguous or conflicting requirements. |
| `environment-doctor` | Ensure a consistent and healthy development environment. |
| `git-conflict-resolver` | Autonomously handle most git merge conflicts. |
| `performance-guardian` | Add a performance verification gate to prevent regressions. |
| `security-auditor` | Add a dedicated security auditing gate. |
| `schema-migration-governor` | Safely manage database schema migrations. |
| `multi-service-orchestrator` | Coordinate work across multiple services in a microservices architecture. |

## CLI Commands

The `ralph` CLI provides the following commands:

| Command | Description |
|---------|-------------|
| `ralph init <name>` | Initialize a new project with the specified template. |
| `ralph fix` | Add Ralph to an existing project for remediation. |
| `ralph run [n]` | Run the Ralph loop for `n` iterations (default 20). |
| `ralph status` | Show the current PRD status and recent progress. |
| `ralph prd` | An interactive wizard to help generate a `prd.json` file. |

## How It Works

The system is built on a few core principles:

1.  **Humans as Architects, AI as the Builder**: The human provides the high-level plan (`CLAUDE.md`, `prd.json`), and the AI executes it.
2.  **External Memory**: State is persisted across iterations in `prd.json` (the task list) and `progress.txt` (the agent's memory).
3.  **Rigorous Verification**: The agent is not allowed to commit code until it has passed a series of verification steps.
4.  **Skill-Based Extension**: Complex edge cases are handled by modular skills that can be invoked by the agent.

## Documentation

For more detailed documentation, see the `/docs` directory:

-   `verification_and_self_correction.md`: Deep dive into the verification gates.
-   `infinite_loop_prevention.md`: Explanation of the circuit breaker mechanism.
-   `edge_cases_and_skills_roadmap.md`: Analysis of edge cases and skill designs.

## License

MIT

## Acknowledgements

-   Geoffrey Huntley for the original Ralph pattern.
-   The Anthropic team for Claude Code and their engineering best practices.
-   The `snarktank/ralph` community for their contributions.
