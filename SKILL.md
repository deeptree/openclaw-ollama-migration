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
