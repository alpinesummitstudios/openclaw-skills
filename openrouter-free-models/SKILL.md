---
name: openrouter-free-models
description: Fetch free models from the OpenRouter API and sync them into the openclaw openrouter provider config. Use when the user asks to update, refresh, or sync free OpenRouter models, or mentions free models from OpenRouter.
---

# OpenRouter Free Models Sync

Syncs free models from the OpenRouter API into `openclaw.json` under the `openrouter` provider.

## What It Does

- Fetches all models from `https://openrouter.ai/api/v1/models`
- Filters for free models (prompt and completion pricing both `"0"`)
- Converts them to openclaw model format with `(free)` appended to the name
- Merges into the existing `openrouter` provider without removing any existing models
- Creates the `openrouter` provider entry if it doesn't exist

## Usage

Run the sync script:

```bash
bash ~/.openclaw/workspace/skills/openrouter-free-models/scripts/sync.sh
```

### Options

```bash
# Dry run — show what would be added without writing
bash scripts/sync.sh --dry-run

# Filter to only text-capable models (skip audio/image-only)
bash scripts/sync.sh --text-only

# Combine
bash scripts/sync.sh --dry-run --text-only
```

### Requirements

- `curl` and `jq` must be installed
- No API key needed (the OpenRouter models endpoint is public)

## OpenClaw Provider Config

The script writes models into the `openrouter` provider with:

- `api`: `"openai"` (OpenRouter is OpenAI-compatible)
- `baseUrl`: `"https://openrouter.ai/api/v1"`
- `apiKey`: must be set manually or via `openclaw auth` (the script preserves any existing key)

After syncing, set your API key if not already configured:

```json
{
  "models": {
    "providers": {
      "openrouter": {
        "apiKey": "sk-or-v1-YOUR_KEY_HERE"
      }
    }
  }
}
```
