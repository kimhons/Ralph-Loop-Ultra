---
name: ralph-dashboard
description: Open the live terminal dashboard showing real-time loop progress, story status grid, cost tracking, and skill results. Use while the autonomous loop is running.
allowed-tools: Bash
---

## Ralph Ultra Live Dashboard

Real-time terminal dashboard for monitoring the autonomous loop.

### What this shows

- Progress bar with current iteration / max
- Story status grid with icons (pass/fail/blocked/pending)
- Elapsed time and cost estimate
- Last skill results
- Live log tail (last 5 entries)

### Usage

```
/ralph-ultra:ralph-dashboard
```

### Controls

- `q` — Quit dashboard
- `r` — Force refresh
- Auto-refreshes every 2 seconds

### Requirements

Terminal with ANSI color support. Falls back gracefully on basic terminals.
