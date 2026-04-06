---
name: openclaw-ollama-migration
description: >
  Complete guide for migrating an OpenClaw AI agent from cloud LLM providers (Anthropic Claude, OpenAI, Google Gemini)
  to locally-hosted models via Ollama (Gemma, Llama, Qwen, Mistral, etc.). Use this skill whenever someone wants to:
  switch OpenClaw to a local model, set up Ollama as a provider, reduce API costs by running models locally,
  troubleshoot OpenClaw + Ollama connection issues (404 errors, auth missing, plugin disabled, tool call failures),
  or understand the trade-offs between cloud and local models in an OpenClaw setup. Also useful when OpenClaw's
  cloud API credits run out and users need a fallback to keep their agent running.
---

# Migrating OpenClaw from Cloud APIs to Local Ollama Models

This guide walks through the complete process of switching an OpenClaw agent from cloud-hosted LLM providers
(Anthropic, OpenAI, Google) to a locally-running model served by Ollama. It covers installation, configuration,
plugin activation, and troubleshooting — distilled from real-world migration experience.

## Why migrate to local models?

Cloud API providers charge per token and can hit rate limits or credit exhaustion unexpectedly. Running a local
model via Ollama gives you unlimited free inference with zero API costs. The trade-off is reduced capability —
local models (especially smaller ones) have weaker instruction following, smaller context windows, and limited
tool-use ability compared to frontier cloud models. This guide helps you make that switch smoothly and understand
what to expect.

---

## Prerequisites

- **OpenClaw** installed and previously configured with a cloud provider
- **Ollama** installed on the same machine running the OpenClaw gateway
- Enough RAM/VRAM for your chosen model (see model sizing below)

---

## Step 1: Install Ollama and pull a model

### Install Ollama

```bash
# macOS (Homebrew)
brew install ollama

# Linux
curl -fsSL https://ollama.ai/install.sh | sh

# Or download from https://ollama.com/download
```

### Start the Ollama server

```bash
ollama serve
```

On macOS, Ollama typically runs as a background service automatically after installation.
Verify it's running:

```bash
curl http://localhost:11434/api/version
```

You should get a JSON response with version info. If you get "connection refused", Ollama isn't running.

### Pull a model

```bash
# Recommended starting points
ollama pull gemma4:e2b      # ~7GB, good balance of speed and quality
ollama pull gemma4:e4b      # ~10GB, better quality, needs more RAM
ollama pull qwen3:8b         # ~5GB, strong multilingual support
ollama pull llama3.1:8b      # ~5GB, good general purpose

# Verify the model is available
ollama list
```

### Quick sanity test

Before touching OpenClaw, verify the model works:

```bash
curl http://localhost:11434/api/generate -d '{
  "model": "gemma4:e2b",
  "prompt": "Hello, respond with one sentence.",
  "stream": false
}'
```

If you get a JSON response with a `"response"` field, the model is working. If not, fix Ollama first
before proceeding — OpenClaw issues will be impossible to diagnose if the model itself isn't responding.

---

## Step 2: Configure OpenClaw

OpenClaw uses two configuration files that both need updating. The paths below use `~/.openclaw/` as
the default installation directory — adjust if yours differs.

### 2.1 — Main config: `~/.openclaw/openclaw.json`

Add an `ollama` entry under `models.providers`:

```json
{
  "models": {
    "providers": {
      "ollama": {
        "baseUrl": "http://127.0.0.1:11434/v1",
        "apiKey": "ollama-local",
        "api": "openai-completions",
        "models": [
          {
            "id": "gemma4:e2b",
            "name": "Gemma 4 E2B (Local)",
            "api": "openai-completions",
            "reasoning": false,
            "input": ["text"],
            "cost": {
              "input": 0,
              "output": 0,
              "cacheRead": 0,
              "cacheWrite": 0
            },
            "contextWindow": 32768,
            "maxTokens": 8192
          }
        ]
      }
    }
  }
}
```

**Critical fields:**

| Field | Correct value | Why it matters |
|-------|--------------|----------------|
| `baseUrl` | `http://127.0.0.1:11434/v1` | Must include `/v1` — Ollama's OpenAI-compatible endpoint lives there. Without it you get 404 errors. |
| `api` | `"openai-completions"` | Do NOT use `"ollama"` even though it seems logical. OpenClaw routes requests through the OpenAI-compatible layer. Using `"ollama"` causes 404s. |
| `reasoning` | `false` | Local models don't support reasoning/thinking mode. Setting this to `true` causes tool-call format conflicts. |
| `cost` | all zeros | Local inference is free. Setting this to zero prevents cost tracking noise. |
| `contextWindow` | model-dependent | Check your model's actual context size. Gemma 4 supports 32k-128k depending on available memory. Don't set this higher than your RAM can handle — quality degrades when the model runs out of KV cache space. |

**Model ID must exactly match `ollama list` output.** If `ollama list` shows `gemma4:e2b`, use exactly
`"gemma4:e2b"` — not `"gemma:e2b"`, not `"gemma4"`, not `"ollama/gemma4:e2b"`.

### 2.2 — Set the default model

In the same `openclaw.json`, update the agent's primary model:

```json
{
  "agents": {
    "defaults": {
      "model": {
        "primary": "ollama/gemma4:e2b"
      },
      "models": {
        "ollama/gemma4:e2b": {
          "alias": "gemma"
        }
      }
    }
  }
}
```

The alias lets you switch models quickly with `/model gemma` in chat.

### 2.3 — Agent models config: `~/.openclaw/agents/main/agent/models.json`

This file mirrors the provider configuration and is what the agent runtime actually reads.
Add the same `ollama` provider block here:

```json
{
  "providers": {
    "ollama": {
      "baseUrl": "http://127.0.0.1:11434/v1",
      "apiKey": "ollama-local",
      "api": "openai-completions",
      "models": [
        {
          "id": "gemma4:e2b",
          "name": "Gemma 4 E2B (Local)",
          "api": "openai-completions",
          "reasoning": false,
          "input": ["text"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 },
          "contextWindow": 32768,
          "maxTokens": 8192
        }
      ]
    }
  }
}
```

Both files must have matching `baseUrl` and `api` values, or you'll get inconsistent behavior.

---

## Step 3: Configure authentication

OpenClaw needs an auth profile for every provider, even local ones that don't require real credentials.

Edit `~/.openclaw/agents/main/agent/auth-profiles.json` and add an entry in `profiles`:

```json
{
  "profiles": {
    "ollama:local": {
      "type": "token",
      "provider": "ollama",
      "token": "ollama-local"
    }
  }
}
```

**Important:** The `type` must be `"token"`, not `"api_key"`. OpenClaw validates this field strictly —
using `"api_key"` results in the auth status showing as `missing` even though a profile exists.

### Verify auth

After adding the profile:

```bash
openclaw models status
```

Look for the ollama line. It should show something like:

```
ollama effective=profiles:...auth-profiles.json | profiles=1 (token=1) | ollama:local=token:marker(ollama-local)
```

If it shows `ollama effective=missing:missing`, the auth profile format is wrong.

---

## Step 4: Enable required plugins

This is the step most people miss. OpenClaw ships with stock plugins for each provider and channel,
but they're disabled by default. You must explicitly enable them:

```bash
# Required: enables the Ollama provider integration
openclaw plugins enable ollama

# Required if using Telegram: enables the Telegram channel
openclaw plugins enable telegram
```

Without the `ollama` plugin enabled, OpenClaw will try to reach Ollama but fail silently or with
cryptic errors. Without the `telegram` plugin, your Telegram bot won't receive or respond to messages
at all — the gateway starts normally but the polling loop never activates.

### Verify plugins

```bash
openclaw plugins list | grep -E "ollama|telegram"
```

Both should show `enabled` in the Status column.

---

## Step 5: Restart and test

```bash
openclaw gateway restart
```

Then verify everything is connected:

```bash
# Check model status
openclaw models status

# Check health
openclaw health
```

### Test via Telegram (if applicable)

Send a message to your bot. If it doesn't respond within 30 seconds, check the error log:

```bash
tail -30 ~/.openclaw/logs/gateway.err.log
```

### Test via CLI

```bash
openclaw chat
```

Type a message and verify the model responds.

---

## Troubleshooting

### HTTP 404: page not found

**Cause:** Wrong `baseUrl` or `api` format.

**Fix:** Ensure `baseUrl` ends with `/v1` and `api` is `"openai-completions"`:
```json
"baseUrl": "http://127.0.0.1:11434/v1",
"api": "openai-completions"
```

Check BOTH `openclaw.json` and `models.json` — they must match.

### ollama effective=missing:missing

**Cause:** Auth profile is missing or uses wrong format.

**Fix:** Add a profile in `auth-profiles.json` with `"type": "token"` (not `"api_key"`):
```json
"ollama:local": {
  "type": "token",
  "provider": "ollama",
  "token": "ollama-local"
}
```

### Telegram bot doesn't respond (no errors in log)

**Cause:** The `telegram` stock plugin is disabled.

**Fix:**
```bash
openclaw plugins enable telegram
openclaw gateway restart
```

Check `gateway.log` — after restart you should see `[telegram]` entries indicating the polling loop started.

### LLM request failed: network connection error / fetch failed

**Cause:** Ollama isn't running or went to sleep.

**Fix:** Verify Ollama is up:
```bash
curl http://localhost:11434/api/version
```

If Ollama is installed as a desktop app (macOS), it may stop when the app is closed or the machine sleeps.
Consider running it as a service:
```bash
# macOS LaunchAgent (if installed via Homebrew)
brew services start ollama

# Linux systemd
sudo systemctl enable ollama
sudo systemctl start ollama
```

### read tool called without path / malformed tool calls

**Cause:** The local model's tool-use capability is limited. Smaller models (< 13B parameters) often
generate incorrect tool call formats that OpenClaw can't parse.

**Mitigation options:**
- Use a larger model (`gemma4:e4b`, `qwen3:14b`, `llama3.1:70b`)
- Set the model for simple chat only and keep a cloud model as fallback for tool-heavy tasks
- Configure fallbacks in `openclaw.json`:

```json
"subagents": {
  "model": {
    "primary": "ollama/gemma4:e2b",
    "fallbacks": ["google/gemini-2.5-flash", "anthropic/claude-sonnet-4-20250514"]
  }
}
```

### Config hot reload rejected

If you see messages like:
```
config reload skipped (invalid config): models.providers.ollama.api: Invalid option
```

This means you used an invalid value for `api`. Valid options are:
`openai-completions`, `openai-responses`, `openai-codex-responses`, `anthropic-messages`,
`google-generative-ai`, `github-copilot`, `bedrock-converse-stream`, `ollama`.

Despite `ollama` being a valid option, it doesn't work correctly for API routing in practice.
Use `openai-completions` instead.

---

## Model sizing guide

| Model | Size | RAM needed | Context | Quality | Tool Use |
|-------|------|-----------|---------|---------|----------|
| gemma4:e2b | 7 GB | 10 GB | 32k | Good for chat | Weak |
| gemma4:e4b | 10 GB | 14 GB | 32k | Better reasoning | Moderate |
| qwen3:8b | 5 GB | 8 GB | 128k | Strong multilingual | Moderate |
| llama3.1:8b | 5 GB | 8 GB | 128k | Good general | Moderate |
| llama3.1:70b | 40 GB | 48 GB | 128k | Near cloud quality | Good |
| qwen3:32b | 18 GB | 24 GB | 128k | Strong reasoning | Good |

For OpenClaw agents that rely heavily on tool use (file reading, web search, code execution),
models under 13B parameters will struggle. Consider a hybrid approach — local model for basic chat,
cloud fallback for complex tool-use tasks.

---

## Hybrid setup: local primary + cloud fallback

If you want to minimize costs while keeping reliability, configure the local model as primary
with cloud models as fallbacks:

```json
{
  "agents": {
    "defaults": {
      "model": {
        "primary": "ollama/gemma4:e2b"
      },
      "subagents": {
        "model": {
          "primary": "ollama/gemma4:e2b",
          "fallbacks": [
            "google/gemini-2.5-flash",
            "anthropic/claude-sonnet-4-20250514"
          ]
        }
      }
    }
  }
}
```

This way, simple conversations use the free local model. If the local model fails a tool call
or returns an error, OpenClaw automatically falls back to a cloud model.

---

## Quick migration script

For those who want to automate the setup, here's a script that does everything.
Replace `MODEL_ID` with your actual model from `ollama list`:

```bash
#!/bin/bash
set -e

MODEL_ID="${1:-gemma4:e2b}"
MODEL_NAME="${2:-Gemma 4 Local}"
OPENCLAW_DIR="$HOME/.openclaw"
AGENT_DIR="$OPENCLAW_DIR/agents/main/agent"

echo "Migrating OpenClaw to Ollama model: $MODEL_ID"

# 1. Verify Ollama is running
if ! curl -s http://localhost:11434/api/version > /dev/null 2>&1; then
  echo "Error: Ollama is not running. Start it with: ollama serve"
  exit 1
fi

# 2. Verify model exists
if ! ollama list | grep -q "$MODEL_ID"; then
  echo "Error: Model '$MODEL_ID' not found. Pull it first: ollama pull $MODEL_ID"
  exit 1
fi

# 3. Backup configs
cp "$OPENCLAW_DIR/openclaw.json" "$OPENCLAW_DIR/openclaw.json.bak"
cp "$AGENT_DIR/models.json" "$AGENT_DIR/models.json.bak"
cp "$AGENT_DIR/auth-profiles.json" "$AGENT_DIR/auth-profiles.json.bak"
echo "Configs backed up (.bak)"

# 4. Update models.json
python3 -c "
import json, sys
p='$AGENT_DIR/models.json'
with open(p) as f: d=json.load(f)
d['providers']['ollama']={
  'baseUrl':'http://127.0.0.1:11434/v1',
  'apiKey':'ollama-local',
  'api':'openai-completions',
  'models':[{
    'id':'$MODEL_ID','name':'$MODEL_NAME',
    'api':'openai-completions','reasoning':False,
    'input':['text'],
    'cost':{'input':0,'output':0,'cacheRead':0,'cacheWrite':0},
    'contextWindow':32768,'maxTokens':8192
  }]
}
with open(p,'w') as f: json.dump(d,f,indent=2,ensure_ascii=False)
print('Updated models.json')
"

# 5. Update openclaw.json
python3 -c "
import json
p='$OPENCLAW_DIR/openclaw.json'
with open(p) as f: d=json.load(f)
if 'models' not in d: d['models']={'providers':{}}
d['models']['providers']['ollama']={
  'baseUrl':'http://127.0.0.1:11434/v1',
  'apiKey':'ollama-local',
  'api':'openai-completions',
  'models':[{
    'id':'$MODEL_ID','name':'$MODEL_NAME',
    'api':'openai-completions','reasoning':False,
    'input':['text'],
    'cost':{'input':0,'output':0,'cacheRead':0,'cacheWrite':0},
    'contextWindow':32768,'maxTokens':8192
  }]
}
d.setdefault('agents',{}).setdefault('defaults',{})['model']={'primary':'ollama/$MODEL_ID'}
d['agents']['defaults'].setdefault('models',{})['ollama/$MODEL_ID']={'alias':'local'}
with open(p,'w') as f: json.dump(d,f,indent=2,ensure_ascii=False)
print('Updated openclaw.json')
"

# 6. Update auth-profiles.json
python3 -c "
import json
p='$AGENT_DIR/auth-profiles.json'
with open(p) as f: d=json.load(f)
d['profiles']['ollama:local']={'type':'token','provider':'ollama','token':'ollama-local'}
with open(p,'w') as f: json.dump(d,f,indent=2)
print('Updated auth-profiles.json')
"

# 7. Enable plugins
echo "Enabling plugins..."
openclaw plugins enable ollama 2>/dev/null || echo "Warning: could not enable ollama plugin"
openclaw plugins enable telegram 2>/dev/null || echo "Warning: could not enable telegram plugin (skip if not using Telegram)"

# 8. Restart gateway
echo "Restarting gateway..."
openclaw gateway restart

echo ""
echo "Migration complete! Verify with:"
echo "  openclaw models status"
echo "  openclaw health"
```

Usage:
```bash
chmod +x migrate-to-ollama.sh
./migrate-to-ollama.sh gemma4:e2b "Gemma 4 Local"
```

---

## Phase 2: Memory Restructuring for Small Models

After migrating the model, you'll likely discover your agent has "amnesia" — it no longer remembers
anything about your projects, preferences, or past conversations. This section explains why and how to fix it.

### Why does the agent lose its memory?

OpenClaw's memory system uses a 3-tier markdown hierarchy (`L0_active`, `L1_recent`, `L2_knowledge`)
stored under `~/.openclaw/workspace/memory/`. These files were designed to be injected into the context
of large models with 200k+ token windows. When you switch to a small model (e.g., 32k context), the
memory files alone may consume most of the available context, leaving no room for the conversation,
tool calls, or system prompt.

Additionally:
- The SQLite vector database (`memory/main.sqlite`) may be empty — real memories are often stored
  only as markdown files, not in the vector DB
- `MEMORY.md` in the workspace directory only loads for the **main agent session**
- Messaging channel configs (e.g., Telegram group `systemPrompt` fields) are hardcoded in
  `openclaw.json` and do **not** reference `MEMORY.md`
- Even if you compress `MEMORY.md`, your messaging channels won't see it unless you inject it explicitly

### Solution 1: Compress memory for small context windows

Reduce your multi-file memory (often 20k+ tokens) into a single compact file (~500-1000 tokens).
This is a 95-97% reduction that preserves essential context.

**Compression principles:**
- Telegraphic style — facts and relationships only, no verbose prose
- Priority ordering — most important info first (identity → active projects → tasks → tech stack)
- One line per item — no multi-paragraph descriptions
- Skip historical logs — only keep current state and recent events

**Example compact memory format:**

```markdown
# Core Memory

## Identity
[Your role] — [Organization], [Domain expertise]

## Projects (priority order)
1. project-alpha — [active] Main product, [one-line description]
2. project-beta — [active] Side project, [one-line description]
3. project-gamma — [planning] Future initiative

## Scheduled Jobs
| Job | Schedule | Status |
|-----|----------|--------|
| daily-report | 08:00 weekdays | ✅ |
| blog-post | 05:00 daily | ❌ timeout |

## Tech Stack
- Agent: OpenClaw + Ollama (gemma4:e2b)
- Languages: Python, Node.js, Swift
- Deploy: Cloudflare Pages

## Recent Events
- 2026-04-05: Migrated from cloud API to local Gemma
- 2026-04-01: Completed new project spec
```

**Steps to install:**

```bash
# 1. Backup original memory
cp ~/.openclaw/workspace/MEMORY.md ~/.openclaw/workspace/MEMORY.md.bak
cp -r ~/.openclaw/workspace/memory ~/.openclaw/workspace/memory-backup-$(date +%Y%m%d)

# 2. Write your compressed memory to MEMORY.md
# (create the content manually or with a script)
cat > ~/.openclaw/workspace/MEMORY.md << 'EOF'
# Core Memory
## Identity
...your compressed content here...
EOF

# 3. Restart
openclaw gateway restart
```

### Solution 2: Inject memory into messaging channels

For Telegram (or other messaging integrations), each group has its own `systemPrompt` in
`openclaw.json`. These prompts are completely independent of `MEMORY.md`. You must inject the
compressed memory directly into each group's system prompt.

**Automated injection script** (`inject-memory.py`):

```python
#!/usr/bin/env python3
"""Inject compressed memory into Telegram group systemPrompts."""

import json
import shutil
from pathlib import Path

OPENCLAW_DIR = Path.home() / ".openclaw"
CONFIG_PATH = OPENCLAW_DIR / "openclaw.json"
MEMORY_PATH = OPENCLAW_DIR / "workspace" / "MEMORY.md"
MARKER = "【Core Memory】"

# Read config and memory
with open(CONFIG_PATH) as f:
    config = json.load(f)

with open(MEMORY_PATH) as f:
    memory = f.read().strip()

# Backup config
shutil.copy2(CONFIG_PATH, str(CONFIG_PATH) + ".bak")

# Inject into each Telegram group's systemPrompt
modified = 0
groups = config.get("telegram", {}).get("groups", [])
for group in groups:
    prompt = group.get("systemPrompt", "")
    if MARKER in prompt:
        print(f"  Skipping group (already has memory marker)")
        continue
    group["systemPrompt"] = f"{MARKER}\\n{memory}\\n{MARKER}\\n\\n{prompt}"
    modified += 1

# Save
with open(CONFIG_PATH, "w") as f:
    json.dump(config, f, indent=2, ensure_ascii=False)

print(f"Injected memory into {modified} group(s). Restart gateway to apply.")
```

The `MARKER` makes the script idempotent — running it twice won't duplicate the memory block.

### Token budget planning

When working with small context windows, plan your token budget carefully:

| Component | 32k model | 128k model |
|-----------|-----------|------------|
| System prompt + memory | ~2-4k | ~8-16k |
| User message + history | ~8-12k | ~32-48k |
| Tool calls + responses | ~8-12k | ~32-48k |
| Safety margin | ~4-8k | ~16-32k |

**Rule of thumb:** Keep memory injection under **2k tokens** for 32k models,
under **8k tokens** for 128k models.

### Additional tips

- **Disable `memorySearch`** in `openclaw.json` (`"enabled": false`) — small models generate
  low-quality embeddings that make semantic memory search unreliable
- **Test memory injection:** Ask your agent "What projects are we working on?" — if it says
  "I have no history" or "I cannot access previous conversations", memory isn't reaching the model
- **Always restart gateway** after any config change: `openclaw gateway restart`
- **Keep backups** of original memory files — you'll want them when switching back to a larger model
- **Update memory periodically** — the compact file is a snapshot; set a reminder to refresh it
  when project priorities or status change significantly

---

## Reverting to cloud provider

If you need to switch back:

```bash
# Restore from backups
cp ~/.openclaw/openclaw.json.bak ~/.openclaw/openclaw.json
cp ~/.openclaw/agents/main/agent/models.json.bak ~/.openclaw/agents/main/agent/models.json
cp ~/.openclaw/agents/main/agent/auth-profiles.json.bak ~/.openclaw/agents/main/agent/auth-profiles.json

# Restart
openclaw gateway restart
```

Or simply change the primary model back:
```bash
openclaw models set anthropic/claude-sonnet-4-20250514
openclaw gateway restart
```
