# OpenClaw Ollama Migration

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Shell Script](https://img.shields.io/badge/Shell-Bash-green.svg)](https://www.gnu.org/software/bash/)
[![Ollama](https://img.shields.io/badge/Ollama-Local%20LLM-blue.svg)](https://ollama.com/)

Migrate your [OpenClaw](https://github.com/AirSan/OpenClaw) AI agent from cloud LLM providers (Anthropic Claude, OpenAI, Google Gemini) to locally-hosted models via **Ollama** — zero API costs, full privacy, unlimited inference.

## Why?

Cloud API providers charge per token and can hit rate limits or credit exhaustion unexpectedly. Running a local model via Ollama gives you **unlimited free inference**. The trade-off is reduced capability — local models have weaker instruction following and limited tool-use compared to frontier cloud models. This guide helps you make the switch smoothly.

## Quick Start

### Prerequisites

- **OpenClaw** installed and configured with a cloud provider
- **Ollama** installed ([ollama.com/download](https://ollama.com/download))
- Enough RAM/VRAM for your chosen model (see [Model Sizing](#model-sizing) below)

### One-Click Migration

```bash
# 1. Start Ollama and pull a model
ollama serve &
ollama pull gemma4:e2b

# 2. Run the migration script
chmod +x scripts/migrate-to-ollama.sh
./scripts/migrate-to-ollama.sh gemma4:e2b "Gemma 4 Local"

# 3. Verify
openclaw models status
openclaw health
```

The script automatically:
- Verifies Ollama is running and the model exists
- Backs up all config files (`.bak`)
- Updates `openclaw.json`, `models.json`, and `auth-profiles.json`
- Enables required plugins
- Restarts the gateway

## Installation

```bash
git clone https://github.com/<your-username>/openclaw-ollama-migration.git
cd openclaw-ollama-migration
chmod +x scripts/migrate-to-ollama.sh
```

## Usage

```bash
./scripts/migrate-to-ollama.sh [model_id] [model_name]
```

**Examples:**

```bash
./scripts/migrate-to-ollama.sh gemma4:e2b "Gemma 4 Local"
./scripts/migrate-to-ollama.sh qwen3:8b "Qwen 3 8B"
./scripts/migrate-to-ollama.sh llama3.1:8b "Llama 3.1 8B"
```

If no arguments are given, defaults to `gemma4:e2b`.

## Model Sizing

| Model | Size | RAM Needed | Context | Quality | Tool Use |
|-------|------|-----------|---------|---------|----------|
| `gemma4:e2b` | 7 GB | 10 GB | 32k | Good for chat | Weak |
| `gemma4:e4b` | 10 GB | 14 GB | 32k | Better reasoning | Moderate |
| `qwen3:8b` | 5 GB | 8 GB | 128k | Strong multilingual | Moderate |
| `llama3.1:8b` | 5 GB | 8 GB | 128k | Good general | Moderate |
| `qwen3:32b` | 18 GB | 24 GB | 128k | Strong reasoning | Good |
| `llama3.1:70b` | 40 GB | 48 GB | 128k | Near cloud quality | Good |

> **Tip:** For agents that rely on tool use (file reading, web search, code execution), models under 13B parameters will struggle. Consider a [hybrid setup](#hybrid-setup).

## Hybrid Setup

Minimize costs while keeping reliability — use a local model as primary with cloud fallback:

```json
{
  "agents": {
    "defaults": {
      "model": { "primary": "ollama/gemma4:e2b" },
      "subagents": {
        "model": {
          "primary": "ollama/gemma4:e2b",
          "fallbacks": ["google/gemini-2.5-flash", "anthropic/claude-sonnet-4-20250514"]
        }
      }
    }
  }
}
```

Simple conversations use the free local model. If it fails, OpenClaw automatically falls back to cloud.

## Troubleshooting

| Problem | Cause | Fix |
|---------|-------|-----|
| HTTP 404 | Wrong `baseUrl` or `api` | Ensure `baseUrl` ends with `/v1`, set `api` to `"openai-completions"` |
| `ollama effective=missing:missing` | Bad auth profile | Use `"type": "token"` (not `"api_key"`) in `auth-profiles.json` |
| Telegram bot silent | Plugin disabled | Run `openclaw plugins enable telegram` |
| Network/fetch errors | Ollama not running | Run `ollama serve` or `brew services start ollama` |
| Malformed tool calls | Model too small | Use 13B+ model, or set up cloud fallback |

For detailed troubleshooting, see [SKILL.md](./SKILL.md).

## Reverting

The migration script creates `.bak` backups of all config files. To revert:

```bash
cp ~/.openclaw/openclaw.json.bak ~/.openclaw/openclaw.json
cp ~/.openclaw/agents/main/agent/models.json.bak ~/.openclaw/agents/main/agent/models.json
cp ~/.openclaw/agents/main/agent/auth-profiles.json.bak ~/.openclaw/agents/main/agent/auth-profiles.json
openclaw gateway restart
```

## Project Structure

```
.
├── README.md                        # This file
├── SKILL.md                         # Complete migration guide (Claude Code skill format)
└── scripts/
    └── migrate-to-ollama.sh         # One-click migration script
```

## License

MIT
