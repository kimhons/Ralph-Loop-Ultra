# Enhanced Ralph System: Infinite Loop Prevention

**Author:** Manus AI
**Date:** January 30, 2026

---

## 1. The Problem: The Risk of Infinite Self-Correction

The autonomous self-correction loop is a powerful feature, but it introduces a critical risk: if the agent is unable to fix a persistent or complex bug, it could get stuck in an infinite loop of attempting the same failed fix, wasting time and resources. The v2.1 system lacks an explicit mechanism to detect and break out of such loops.

## 2. The Solution: A Multi-Layered Defense

To mitigate this risk, we will implement a multi-layered defense system that combines prompt-based instructions with script-level safeguards. This system is designed to give the agent a fair chance to fix its own errors while providing a clear escalation path when it gets stuck.

### Layer 1: Per-Error Retry Limit (The Circuit Breaker)

This is the primary defense mechanism, implemented directly in the agent's prompt.

- **Mechanism**: The agent will be instructed to maintain a mental counter for how many times it has attempted to fix the **exact same error** within a single self-correction cycle.
- **Limit**: The retry limit will be set to **3 attempts**.
- **Action on Breach**: If the agent fails to fix the same error after 3 attempts, it will trigger an "escalation protocol."

### Layer 2: The Escalation Protocol (Strategic Retreat)

When the retry limit is breached, the agent will not simply halt. It will execute a strategic retreat to preserve the project's integrity and continue making progress on other tasks.

**Protocol Steps**:

1.  **Log the Failure**: Write a detailed entry in `progress.txt` explaining the persistent error, the attempted fixes, and the reason for escalation.
2.  **Revert Changes**: Use `git reset --hard` to revert all code changes back to the last known good state (the last successful commit).
3.  **Mark as Blocked**: Update the `prd.json` file to modify the current user story:
    -   Set `passes: "blocked"`.
    -   Add a `notes` field explaining that the story is blocked and referencing the `progress.txt` entry.
4.  **Move On**: The agent will then proceed to the next user story in the `prd.json` file, effectively bypassing the problematic task.

### Layer 3: Global Iteration Limit (The Final Backstop)

This safeguard already exists in `ralph.sh` but serves as the ultimate safety net.

- **Mechanism**: The main `ralph.sh` script has a `MAX_ITERATIONS` variable (defaulting to 10) that limits the total number of agent iterations.
- **Purpose**: This ensures that even if the agent gets stuck in some unforeseen way not caught by the other layers, the entire process will eventually time out, preventing runaway execution.

## 3. Implementation Plan

1.  **Update `enhanced_prompt.md`**: Add a new section detailing the retry limit and the full escalation protocol.
2.  **Update `ralph.sh`**: While the global limit exists, I will add comments to clarify its role as a final backstop.
3.  **Update Documentation**: The main `README.md` and other relevant documents will be updated to reflect this new safety feature.
