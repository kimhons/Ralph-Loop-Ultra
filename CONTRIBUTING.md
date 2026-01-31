# Contributing to Ralph Ultra

First off, thank you for considering contributing to Ralph Ultra! It's people like you that make Ralph Ultra such a great tool for autonomous development.

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [How Can I Contribute?](#how-can-i-contribute)
- [Getting Started](#getting-started)
- [Development Workflow](#development-workflow)
- [Skill Development](#skill-development)
- [Coding Standards](#coding-standards)
- [Testing](#testing)
- [Pull Request Process](#pull-request-process)

## Code of Conduct

This project and everyone participating in it is governed by our [Code of Conduct](CODE_OF_CONDUCT.md). By participating, you are expected to uphold this code.

## How Can I Contribute?

### Reporting Bugs

Before creating bug reports, please check existing issues to avoid duplicates. When you create a bug report, include as many details as possible:

- **Use a clear and descriptive title**
- **Describe the exact steps to reproduce the problem**
- **Provide specific examples** to demonstrate the steps
- **Describe the behavior you observed** and what behavior you expected
- **Include logs** from `~/.ralph/logs/` if available
- **Specify your environment**: OS, shell version, Claude Code version

### Suggesting Enhancements

Enhancement suggestions are tracked as GitHub issues. When creating an enhancement suggestion:

- **Use a clear and descriptive title**
- **Provide a step-by-step description** of the suggested enhancement
- **Provide specific examples** of how the enhancement would be used
- **Explain why this enhancement would be useful** to most Ralph Ultra users

### Creating New Skills

Ralph Ultra's power comes from its modular skill system. New skills are always welcome! See the [Skill Development](#skill-development) section for details.

## Getting Started

1. **Fork the repository** on GitHub
2. **Clone your fork** locally:
   ```bash
   git clone https://github.com/YOUR-USERNAME/Ralph-Loop-Ultra.git
   cd Ralph-Loop-Ultra
   ```
3. **Install Ralph Ultra** in development mode:
   ```bash
   sudo ./install.sh
   ```
4. **Create a branch** for your changes:
   ```bash
   git checkout -b feature/your-feature-name
   ```

## Development Workflow

### Directory Structure

```
Ralph-Loop-Ultra/
├── bin/              # Main executable scripts
├── lib/              # Core library modules
│   ├── core/         # Core functionality
│   ├── observability/# Monitoring and logging
│   └── skills/       # Skill runner and utilities
├── skills/           # Individual skill implementations
├── templates/        # Project templates
├── docs/             # Documentation
├── tests/            # BATS test suite
└── examples/         # Example configurations
```

### Making Changes

1. **Keep changes focused**: One feature or fix per pull request
2. **Follow existing patterns**: Look at similar files for style guidance
3. **Test your changes**: Run the test suite before submitting
4. **Update documentation**: Keep docs in sync with code changes
5. **Add tests**: New features should include tests

## Skill Development

Skills are modular components that extend Ralph Ultra's capabilities. Each skill lives in `skills/SKILL-NAME/`.

### Skill Structure

```
skills/your-skill-name/
├── SKILL.md          # Skill documentation (required)
├── skill.sh          # Main skill script (optional)
├── prompts/          # Sub-agent prompts (optional)
└── tests/            # Skill-specific tests (recommended)
```

### SKILL.md Format

Every skill must have a `SKILL.md` file with frontmatter:

```markdown
---
name: your-skill-name
description: Brief description of what the skill does
allowed-tools: Bash, Read, Edit, Grep  # Tools the skill can use
---

## Skill Name

Detailed description...

### When to Use

- Bullet point list of scenarios

### How It Works

Step-by-step explanation...

### Usage

Example commands and output...
```

### Skill Development Guidelines

1. **Single Responsibility**: Each skill should do one thing well
2. **Idempotent**: Skills should be safe to run multiple times
3. **Error Handling**: Always handle errors gracefully
4. **Logging**: Use the logger from `lib/core/logger.sh`
5. **Documentation**: Clear examples and use cases in SKILL.md

## Coding Standards

### Shell Scripts

- **Use `#!/usr/bin/env bash`** for portability
- **Set strict mode**: `set -euo pipefail` at the start of scripts
- **Quote variables**: Always use `"$var"` not `$var`
- **Use `[[` for conditionals**: Prefer `[[ ]]` over `[ ]`
- **Functions over scripts**: Modularize with functions
- **Comments**: Explain why, not what
- **Error messages**: Always include context in error messages

### Bash 3.2 Compatibility

Ralph Ultra supports macOS with its default Bash 3.2. Avoid:
- Associative arrays (bash 4+)
- `mapfile`/`readarray` (bash 4+)
- `**` globstar (bash 4+)

Use instead:
- Traditional indexed arrays
- `while read` loops
- Explicit `find` commands

### Code Style

```bash
#!/usr/bin/env bash
set -euo pipefail

# Good: descriptive function name, error handling
function validate_config() {
  local config_file="$1"
  
  if [[ ! -f "$config_file" ]]; then
    echo "Error: Config file not found: $config_file" >&2
    return 1
  fi
  
  # Validate JSON
  if ! jq empty "$config_file" 2>/dev/null; then
    echo "Error: Invalid JSON in $config_file" >&2
    return 1
  fi
  
  return 0
}

# Usage
if ! validate_config "prd.json"; then
  exit 1
fi
```

## Testing

Ralph Ultra uses [BATS](https://github.com/bats-core/bats-core) for testing.

### Running Tests

```bash
# Run all tests
bats tests/

# Run specific test file
bats tests/test_json.bats

# Run specific test
bats tests/test_json.bats --filter "parse valid JSON"
```

### Writing Tests

Create test files in `tests/` with `.bats` extension:

```bash
#!/usr/bin/env bats

load test_helper

@test "function name: successful case" {
  run your_function "arg1" "arg2"
  assert_success
  assert_output "expected output"
}

@test "function name: error case" {
  run your_function "bad_arg"
  assert_failure
  assert_output --partial "Error:"
}
```

### Test Coverage

- **Core modules**: 100% coverage required
- **Skills**: Test happy path and error cases
- **Integration tests**: For end-to-end scenarios

## Pull Request Process

### Before Submitting

1. **Run tests**: `bats tests/`
2. **Run shellcheck**: `shellcheck bin/* lib/**/*.sh`
3. **Test manually**: Verify your changes work in real scenarios
4. **Update docs**: Keep README and docs/ in sync
5. **Update CHANGELOG**: Add entry under "Unreleased"

### PR Guidelines

1. **Clear title**: Describe what the PR does
2. **Description**: Explain why this change is needed
3. **Link issues**: Reference related issues with "Fixes #123"
4. **Small PRs**: Keep changes focused and reviewable
5. **Clean commits**: Squash work-in-progress commits

### PR Template

Your PR should include:

```markdown
## Description
Brief description of changes

## Motivation
Why is this change needed?

## Changes
- Bullet list of changes

## Testing
How was this tested?

## Checklist
- [ ] Tests pass
- [ ] Documentation updated
- [ ] CHANGELOG updated
- [ ] Follows coding standards
```

### Review Process

1. **Automated checks**: GitHub Actions will run tests
2. **Code review**: Maintainers will review your code
3. **Address feedback**: Make requested changes
4. **Approval**: Once approved, maintainers will merge

## Questions?

- **Documentation**: Check [docs/](docs/)
- **Examples**: See [examples/](examples/)
- **Issues**: Search existing [issues](https://github.com/kimhons/Ralph-Loop-Ultra/issues)
- **Discussions**: Start a [discussion](https://github.com/kimhons/Ralph-Loop-Ultra/discussions)

## License

By contributing, you agree that your contributions will be licensed under the MIT License.

## Recognition

Contributors will be recognized in:
- GitHub contributors page
- CHANGELOG.md for significant contributions
- Special mentions in release notes

Thank you for making Ralph Ultra better! 🚀
