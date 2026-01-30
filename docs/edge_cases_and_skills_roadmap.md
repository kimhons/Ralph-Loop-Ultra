# Enhanced Ralph System: Edge Cases & Skills Roadmap v2

**Author:** Manus AI
**Date:** January 30, 2026

---

## Part 1: Uncovered Edge Cases

(This section remains unchanged from the previous version)

---

## Part 2: Ten Skills to Create a Coding Beast (v2 - Research-Enhanced)

To address the identified edge cases and transform Claude Code into a truly autonomous agent, I have refined the initial 10 skills, incorporating industry best practices in **Context Engineering**, **Sub-Agent Delegation**, and **Self-Healing Systems**.

### Skill 1: `deep-codebase-navigator` (with Context-Aware Sub-Agent)

**Purpose**: Combat context window overflow by creating and maintaining a compressed, semantic index of the codebase.

**Capabilities (v2)**:
- **Delegates to a `CodeIndexer` Sub-Agent**: This specialized sub-agent runs in its own context window.
- **AST-Based Semantic Indexing**: The sub-agent parses the entire codebase into an Abstract Syntax Tree (AST) to build a graph of classes, functions, dependencies, and call sites.
- **Compressed Context Generation**: It creates a high-density, low-token summary of the codebase, including key interfaces and module responsibilities.
- **On-Demand Deep Dives**: The main agent can query the sub-agent (e.g., "Show me the implementation of the `UserRepository` class") to pull specific, relevant code into its active context window.

**Edge Cases Addressed**: Context Window Overflow.

---

### Skill 2: `flaky-test-detector` (with Statistical Analysis)

**Purpose**: Identify and quarantine non-deterministic tests to prevent the agent from getting stuck in a self-correction loop on a non-existent bug.

**Capabilities (v2)**:
- **Statistical Anomaly Detection**: Runs the test suite multiple times (e.g., 5x) and flags any test that fails even once as potentially flaky.
- **Root Cause Hypothesis**: If a test is flaky, the agent will analyze the test code and the code-under-test to hypothesize a root cause (e.g., race condition, unmocked time dependency).
- **Automated Quarantining**: Automatically adds a `@skip(reason="flaky")` marker to the test and creates a new user story in `prd.json` to fix the flakiness.

**Edge Cases Addressed**: Flaky Tests.

---

### Skill 3: `mcp-tool-manager` (formerly `external-api-mocker`)

**Purpose**: Seamlessly switch between live and mocked external dependencies using the Model Context Protocol (MCP).

**Capabilities (v2)**:
- **MCP Integration**: The agent will be configured to use tools via an MCP server.
- **Dynamic Tool Switching**: The `CLAUDE.md` file will define both a `live_tools` and `mock_tools` configuration.
- **Automatic Mock Generation**: If a mock tool is not found, the agent will attempt to generate one based on the live tool's OpenAPI specification.
- **Environment-Based Selection**: The `ralph.sh` script will automatically select the `mock_tools` for local development and testing, and can be flagged to use `live_tools` for production deployments.

**Edge Cases Addressed**: External Service Dependency.

---

### Skill 4: `requirement-analyzer` (formerly `requirement-clarifier`)

**Purpose**: Proactively identify, analyze, and resolve ambiguous or conflicting requirements before a single line of code is written.

**Capabilities (v2)**:
- **Delegates to a `RequirementAnalyst` Sub-Agent**: This sub-agent specializes in natural language understanding and logical reasoning.
- **Conflict Detection**: The sub-agent cross-references new user stories against the entire existing `prd.json` and the codebase summary from the `CodeIndexer` to find logical conflicts.
- **Ambiguity Scoring**: It scores user stories for ambiguity based on a configurable list of vague keywords ("fast", "better", "easy", "intuitive").
- **Interactive Clarification**: If ambiguity or conflicts are found, the agent will mark the story as `blocked-requirement` and add a `clarification_needed` field with a list of specific questions for the human architect.

**Edge Cases Addressed**: Ambiguous or Conflicting Requirements.

---

### Skill 5: `environment-doctor`

(This skill remains largely unchanged, as its scope is simple and well-defined.)

---

### Skill 6: `git-conflict-resolver` (with Semantic Merge)

**Purpose**: Autonomously handle most `git merge` conflicts by understanding the semantic intent of the code.

**Capabilities (v2)**:
- **Delegates to a `MergeConflict` Sub-Agent**: This sub-agent is invoked only when a `git merge` fails.
- **Three-Way Semantic Diff**: The sub-agent analyzes the `main` branch, the feature branch, and their common ancestor to understand the *intent* of the conflicting changes, not just the text.
- **Automated Resolution**: It can resolve common conflicts like simultaneous additions to the same file, or refactoring on one branch while a feature is added on another.
- **Escalation with Report**: For truly complex conflicts, it generates a detailed merge conflict report and marks the story as `blocked-merge`.

**Edge Cases Addressed**: Merge Conflicts.

---

### Skill 7: `performance-guardian`

(This skill remains largely unchanged, as its scope is simple and well-defined.)

---

### Skill 8: `security-auditor` (formerly `security-scanner`)

**Purpose**: Add a dedicated, non-negotiable security auditing gate to the verification pipeline.

**Capabilities (v2)**:
- **Multi-Tool Scanning**: Integrates with a suite of security tools (e.g., `semgrep` for SAST, `npm audit` for dependency scanning, `trivy` for container scanning).
- **OWASP Top 10 Alignment**: The agent's prompt will be updated to include knowledge of the OWASP Top 10, allowing it to reason about potential vulnerabilities during code generation.
- **Self-Healing Remediation**: When a vulnerability is found, the scanner's output is fed directly into the self-correction loop with a high-priority mandate to fix it.

**Edge Cases Addressed**: Security Vulnerabilities.

---

### Skill 9: `schema-migration-governor` (formerly `planner`)

**Purpose**: Safely and autonomously manage the entire lifecycle of database schema migrations.

**Capabilities (v2)**:
- **Delegates to a `MigrationGovernor` Sub-Agent**: This sub-agent is an expert in database administration.
- **Destructive Operation Detection**: The sub-agent will explicitly halt and require human confirmation in the PRD (e.g., `allowDestructiveMigration: true`) before generating any migration that drops a column or table.
- **Shadow Database Testing**: It will spin up a temporary "shadow" database, apply the new migration, and run tests to ensure data integrity before the migration is applied to the main development database.
- **Automatic Rollback Generation**: For every `up` migration, a corresponding `down` migration is automatically generated and tested.

**Edge Cases Addressed**: Database Schema Migrations.

---

### Skill 10: `multi-service-orchestrator` (The Conductor Agent)

**Purpose**: Transform the Ralph agent into a "Conductor Agent" that can manage and coordinate work across multiple services in a microservices architecture.

**Capabilities (v2)**:
- **Master/Sub-Agent Architecture**: The main Ralph agent becomes a Conductor. For each service defined in `services.json`, it can spawn a dedicated Ralph sub-agent.
- **Cross-Service Dependency Graph**: It builds a dependency graph based on shared API contracts (e.g., OpenAPI specs, gRPC protobufs).
- **Fan-Out/Fan-In Operations**: When a shared contract changes, the Conductor fans out tasks to all dependent sub-agents and waits for them all to complete their verification gates before proceeding.
- **Distributed Testing**: It can orchestrate end-to-end tests that span multiple services.

**Edge Cases Addressed**: Multi-Service Architectures.

---

## Summary Table (v2)

| Skill | Primary Edge Case | Complexity | Impact | Key Enhancement |
|-------|-------------------|------------|--------|-----------------|
| `deep-codebase-navigator` | Context Window Overflow | High | Critical | Sub-Agent for Indexing |
| `flaky-test-detector` | Flaky Tests | Medium | High | Statistical Analysis |
| `mcp-tool-manager` | External Service Dependency | Medium | High | MCP Integration |
| `requirement-analyzer` | Ambiguous Requirements | Medium | High | Sub-Agent for Analysis |
| `environment-doctor` | Environment Drift | Low | Medium | N/A |
| `git-conflict-resolver` | Merge Conflicts | High | Medium | Semantic Merge Sub-Agent |
| `performance-guardian` | Performance Regressions | Medium | Medium | N/A |
| `security-auditor` | Security Vulnerabilities | Medium | High | OWASP-Awareness |
| `schema-migration-governor` | Database Migrations | High | High | Shadow DB Testing |
| `multi-service-orchestrator` | Multi-Service Architectures | High | Critical | Conductor/Sub-Agent Model |
