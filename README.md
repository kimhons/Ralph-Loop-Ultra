# Enhanced Ralph for Claude Code v3.1

**Author**: Kimal Honour Djam

An advanced, Anthropic-aligned autonomous development system for Claude Code. This system enables fully autonomous, error-free, production-level app development for both new projects and fixing incomplete ones.

---

## Table of Contents

1.  [Overview](#overview)
2.  [The Methodology](#the-methodology)
3.  [Installation](#installation)
    *   [One-Link Installation (Easiest)](#one-link-installation-easiest)
    *   [Manual Installation](#manual-installation)
4.  [Quick Start Guide](#quick-start-guide)
    *   [For New Projects](#for-new-projects)
    *   [For Existing Projects](#for-existing-projects)
5.  [The 10 Skills](#the-10-skills)
6.  [CLI Commands Reference](#cli-commands-reference)
7.  [How It Works](#how-it-works)
8.  [Documentation](#documentation)
9.  [License](#license)
10. [Acknowledgements](#acknowledgements)

---

## Overview

Enhanced Ralph is a methodology and toolset that transforms Claude Code into a relentless, self-correcting development agent. It is based on the original "Ralph Wiggum" pattern by Geoffrey Huntley and incorporates best practices from Anthropic's engineering team for building effective AI agents.

The core philosophy is simple: **Plan → Implement → Verify → Learn → Repeat**.

---

## The Methodology

The system operates in three distinct phases, moving from human-led architectural decisions to a fully autonomous AI-driven development loop.

### Main Workflow

This flowchart illustrates the end-to-end process, from initial setup to final completion.

![Main Workflow](docs/diagrams/main_workflow.png)

The workflow is divided into three main phases:

1.  **Phase 1: Human-Led Setup (The Architect)**: This phase involves the initial project setup using the `ralph init` or `ralph fix` commands, followed by the critical human-led task of defining the project blueprint in `CLAUDE.md` and the task list in `prd.json`.

2.  **Phase 2: AI-Led Autonomous Loop (The Builder)**: Once the setup is complete, the AI takes over, entering a continuous loop of context gathering, planning, implementation, and verification. A key feature of this enhanced system is the robust self-correction loop, where the agent autonomously debugs and fixes its own errors until all verification gates pass.

3.  **Phase 3: Completion**: The loop continues until all user stories in `prd.json` are marked as complete, at which point the agent signals completion, and the project is finished.

### The Verification Gates

A non-negotiable, 5-stage quality assurance pipeline that all code must pass before being committed.

![Verification Gates](docs/diagrams/verification_gates.png)

| Gate | Purpose | Pass Criteria |
|------|---------|---------------|
| **Gate 1: Static Analysis** | Catches syntax errors, style violations. | Linter (ESLint/Ruff) exits with zero errors. |
| **Gate 2: Type Checking** | Ensures type safety. | Type checker (TypeScript/MyPy) exits with zero errors. |
| **Gate 3: Automated Tests** | Verifies logical correctness. | All unit, integration, and e2e tests pass. |
| **Gate 4: Security Audit** | Identifies vulnerabilities. | No HIGH or CRITICAL vulnerabilities found. |
| **Gate 5: Browser Verification** | Visually confirms UI changes. | Visual output matches the acceptance criteria. |

### The Self-Correction Loop

When any verification gate fails, the agent enters an autonomous debugging loop to diagnose and fix the issue.

![Self-Correction Loop](docs/diagrams/self_correction.png)

The self-correction loop follows a 5-step protocol:

1.  **Analyze the Error**: Read the error message, file, line number, and stack trace.
2.  **Diagnose the Root Cause**: Formulate a hypothesis about what caused the failure.
3.  **Formulate a Micro-Plan**: Create a small, targeted plan to fix the specific issue.
4.  **Implement the Fix**: Make the necessary code changes.
5.  **Restart Verification from Gate 1**: This is crucial—the agent must re-run *all* checks to ensure the fix didn't introduce new problems.

A **circuit breaker** mechanism prevents infinite loops: if the agent fails to fix the same error after 3 attempts, it triggers an **Escalation Protocol**, which reverts the code, marks the story as "blocked", and moves on to the next task.

---

## Installation

### One-Link Installation (Easiest)

For users with no coding background, simply copy and paste the following prompt into Claude Code:

> **Prompt to paste into Claude Code:**
>
> ```
> Please install the Enhanced Ralph system for me. Here is the repository:
> https://github.com/kimhons/enhanced-ralph-claude-code
>
> Clone it, run the installer, and confirm when it's ready.
> ```

Claude Code will handle the entire installation process for you.

### Manual Installation

For users who prefer to install manually, follow these steps in your terminal:

```bash
# Step 1: Clone the repository
git clone https://github.com/kimhons/enhanced-ralph-claude-code.git

# Step 2: Navigate to the directory
cd enhanced-ralph-claude-code

# Step 3: Run the installer (requires sudo)
sudo ./install.sh
```

After installation, the `ralph` command will be available globally on your system.

---

## Quick Start Guide

### For New Projects

**Step 1: Initialize your project**

Open your terminal and run the following command, replacing `my-new-app` with your desired project name and `nextjs` with your preferred template (`nextjs`, `python`, or `node`).

```bash
ralph init my-new-app --template nextjs
```

This command creates a new directory with all the necessary Ralph files pre-configured.

**Step 2: Configure your blueprint**

Navigate into your new project directory and edit the two key configuration files:

*   `CLAUDE.md`: This is the "brain" of the project. Fill it out with extreme detail about your project's architecture, coding standards, and commands.
*   `prd.json`: This is the "task list". Define each feature or bug fix as a "user story" with clear acceptance criteria.

**Step 3: Run the agent**

Once your configuration is complete, start the autonomous development loop:

```bash
cd my-new-app
ralph run
```

The agent will now work through each user story in `prd.json` until all are complete.

### For Existing Projects

**Step 1: Navigate to your project directory**

```bash
cd /path/to/your/project
```

**Step 2: Add Ralph and analyze the codebase**

```bash
ralph fix --analyze
```

This command will add the Ralph configuration files to your project and generate an analysis report to help you understand the current state of the codebase.

**Step 3: Perform the assessment**

*   Use the generated `.ralph/analysis_report.md` to help you fill out `CLAUDE.md` with extreme detail.
*   Define your bug fixes and feature completions in `.ralph/prd.json`.

**Step 4: Run the agent**

```bash
ralph run
```

---

## The 10 Skills

This system is equipped with 10 advanced skills to handle complex development scenarios:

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

---

## CLI Commands Reference

The `ralph` CLI provides the following commands:

| Command | Description |
|---------|-------------|
| `ralph init <name> [--template <type>]` | Initialize a new project with the specified template (`nextjs`, `python`, `node`). |
| `ralph fix [--analyze]` | Add Ralph to an existing project. Use `--analyze` to generate a codebase report. |
| `ralph run [n]` | Run the Ralph loop for `n` iterations (default 20). |
| `ralph status` | Show the current PRD status and recent progress. |
| `ralph prd` | An interactive wizard to help generate a `prd.json` file. |

---

## How It Works

The system is built on a few core principles:

1.  **Humans as Architects, AI as the Builder**: The human provides the high-level plan (`CLAUDE.md`, `prd.json`), and the AI executes it.
2.  **External Memory**: State is persisted across iterations in `prd.json` (the task list) and `progress.txt` (the agent's memory).
3.  **Rigorous Verification**: The agent is not allowed to commit code until it has passed a series of verification steps.
4.  **Skill-Based Extension**: Complex edge cases are handled by modular skills that can be invoked by the agent.

---

## Documentation

For more detailed documentation, see the `/docs` directory:

| Document | Description |
|----------|-------------|
| `verification_and_self_correction.md` | Deep dive into the verification gates. |
| `infinite_loop_prevention.md` | Explanation of the circuit breaker mechanism. |
| `edge_cases_and_skills_roadmap.md` | Analysis of edge cases and skill designs. |
| `one_link_install.md` | How the one-link installation works. |

---

## License

MIT

---

## Acknowledgements

*   Geoffrey Huntley for the original Ralph pattern.
*   The Anthropic team for Claude Code and their engineering best practices.
*   The `snarktank/ralph` community for their contributions.
