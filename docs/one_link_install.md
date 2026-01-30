# One-Link Installation for Claude Code

The one-link installation feature is designed to provide a seamless setup experience for users with no coding background. It works by leveraging a simple yet powerful mechanism: a URL query parameter that triggers a specific action in a hypothetical Claude Code environment.

## The URL

```
https://github.com/kimhons/enhanced-ralph-claude-code?install=true
```

## How It Works

1.  **User Action**: The user pastes the URL above into their Claude Code prompt.

2.  **Claude Code Detection (Hypothetical)**: A hypothetical, enhanced version of Claude Code would be configured to recognize specific GitHub URLs with a query parameter like `?install=true`.

3.  **Script URL Construction**: Upon detecting this pattern, Claude Code would automatically construct the URL to the `auto_install.sh` script in the repository. For example:
    ```
    https://raw.githubusercontent.com/kimhons/enhanced-ralph-claude-code/main/auto_install.sh
    ```

4.  **Automated Execution**: Claude Code would then execute the following command in its sandboxed environment:
    ```bash
    bash -c "$(curl -fsSL https://raw.githubusercontent.com/kimhons/enhanced-ralph-claude-code/main/auto_install.sh)"
    ```

5.  **Installation Process**: The `auto_install.sh` script takes over, cloning the repository and running the main `install.sh` script.

6.  **User Confirmation**: The user sees the output of the script and is presented with a confirmation message and next steps.

This mechanism abstracts away all the technical details of `git`, `chmod`, and `sudo`, providing a true one-click installation experience for non-technical users.
