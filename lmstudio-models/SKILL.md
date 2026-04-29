---
name: lmstudio-models
description: Fetch loaded and available models from a LM Studio server and sync them into the openclaw lmstudio provider config. Use when the user asks to update, refresh, or sync LM Studio models.
---

# LM Studio Models Sync

Syncs models from a LM Studio server into `openclaw.json` under the `lmstudio` provider.

## What It Does

- Fetches all models from the LM Studio native API (`/api/v0/models`)
- Skips embedding models automatically
- Detects vision (vlm) vs text-only (llm) models
- Uses the server-reported `max_context_length`
- Merges into the existing `lmstudio` provider without removing manually added models
- Updates `agents.defaults.models` so they appear in `/models`
- Restarts the openclaw gateway

## Usage

```bash
bash ~/.openclaw/workspace/skills/lmstudio-models/scripts/sync.sh
```

### Options

```bash
# Dry run — show what would be added without writing
bash scripts/sync.sh --dry-run

# Use a different LM Studio host
bash scripts/sync.sh --host http://192.168.1.100:1234

# Only include currently loaded models
bash scripts/sync.sh --loaded-only

# Skip gateway restart
bash scripts/sync.sh --no-restart
```

### Requirements

- `curl` and `jq` must be installed
- LM Studio server must be reachable on the network
