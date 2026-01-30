# Enhanced Ralph System for Claude Code

This repository provides a fully automated, production-focused methodology for leveraging Claude Code to build and fix software autonomously. It is the result of deep research into the original Ralph method, official Anthropic best practices, and real-world community insights.

## Features

- **Automated Project Scaffolding**: `ralph init` for new projects, `ralph fix` for existing ones.
- **Framework-Specific Templates**: Includes templates for Next.js, Python, and Node.js.
- **Enhanced Agent Prompting**: A refined `prompt.md` that enforces a Plan -> Implement -> Verify -> Learn loop.
- **Robust Verification**: Multi-stage verification (lint, types, tests, browser) is built into the core workflow.
- **Self-Correction Loop**: The agent is instructed to autonomously debug and fix its own errors.
- **CLI for Easy Management**: A simple `ralph` command to initialize, run, and check the status of your autonomous agent.

## Installation

To install the `ralph` CLI, run the following command:

```bash
sudo ./install.sh
```

This will create symbolic links to the CLI tools in `/usr/local/bin`, making them accessible from anywhere on your system.

## Quick Start

### For New Projects

1.  **Initialize your project**:
    ```bash
    ralph init my-new-app --template nextjs
    ```

2.  **Configure your blueprint**:
    -   Edit `my-new-app/CLAUDE.md` to match your project specifics.
    -   Edit `my-new-app/.ralph/prd.json` to define your user stories.

3.  **Run the agent**:
    ```bash
    cd my-new-app
    ralph run
    ```

### For Existing Projects

1.  **Navigate to your project directory**:
    ```bash
    cd /path/to/your/project
    ```

2.  **Add Ralph and analyze the codebase**:
    ```bash
    ralph fix --analyze
    ```

3.  **Perform the assessment**:
    -   Use the generated `.ralph/analysis_report.md` to help you fill out `CLAUDE.md` with extreme detail.
    -   Define your bug fixes and feature completions in `.ralph/prd.json`.

4.  **Run the agent**:
    ```bash
    ralph run
    ```

## CLI Commands

- `ralph init <name>`: Initialize a new project.
- `ralph fix`: Add Ralph to an existing project.
- `ralph run [n]`: Run the Ralph loop for `n` iterations (default 20).
- `ralph status`: Show the current PRD status and recent progress.
- `ralph prd`: An interactive wizard to help you generate a `prd.json` file.

## How It Works

The system is built on a few core principles:

1.  **Humans as Architects, AI as the Builder**: The human provides the high-level plan (`CLAUDE.md`, `prd.json`), and the AI executes it.
2.  **External Memory**: State is persisted across iterations in `prd.json` (the task list) and `progress.txt` (the agent's memory).
3.  **Rigorous Verification**: The agent is not allowed to commit code until it has passed a series of verification steps, including linting, type checks, tests, and even visual confirmation for UI changes.

This repository packages this entire methodology into a simple, automated, and easy-to-use CLI.
