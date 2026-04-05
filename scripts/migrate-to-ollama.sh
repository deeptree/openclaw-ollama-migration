#!/bin/bash
# OpenClaw → Ollama Migration Script
# Usage: ./migrate-to-ollama.sh [model_id] [model_name]
# Example: ./migrate-to-ollama.sh gemma4:e2b "Gemma 4 Local"

set -e

MODEL_ID="${1:-gemma4:e2b}"
MODEL_NAME="${2:-Local Model}"
OPENCLAW_DIR="$HOME/.openclaw"
AGENT_DIR="$OPENCLAW_DIR/agents/main/agent"

echo ""
echo "🦞 OpenClaw → Ollama Migration"
echo "   Model: $MODEL_ID ($MODEL_NAME)"
echo ""

# 1. Verify Ollama is running
echo "[1/8] Checking Ollama..."
if ! curl -s http://localhost:11434/api/version > /dev/null 2>&1; then
  echo "  ✗ Ollama is not running. Start it with: ollama serve"
  exit 1
fi
echo "  ✓ Ollama is running"

# 2. Verify model exists
echo "[2/8] Checking model..."
if ! ollama list | grep -q "$MODEL_ID"; then
  echo "  ✗ Model '$MODEL_ID' not found. Pull it first: ollama pull $MODEL_ID"
  exit 1
fi
echo "  ✓ Model $MODEL_ID found"

# 3. Verify OpenClaw config exists
echo "[3/8] Checking OpenClaw config..."
if [ ! -f "$OPENCLAW_DIR/openclaw.json" ]; then
  echo "  ✗ OpenClaw config not found at $OPENCLAW_DIR/openclaw.json"
  exit 1
fi
echo "  ✓ Config found"

# 4. Backup configs
echo "[4/8] Backing up configs..."
cp "$OPENCLAW_DIR/openclaw.json" "$OPENCLAW_DIR/openclaw.json.bak"
[ -f "$AGENT_DIR/models.json" ] && cp "$AGENT_DIR/models.json" "$AGENT_DIR/models.json.bak"
[ -f "$AGENT_DIR/auth-profiles.json" ] && cp "$AGENT_DIR/auth-profiles.json" "$AGENT_DIR/auth-profiles.json.bak"
echo "  ✓ Backed up to .bak files"

# 5. Update models.json
echo "[5/8] Updating models.json..."
if [ -f "$AGENT_DIR/models.json" ]; then
  python3 -c "
import json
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
"
  echo "  ✓ models.json updated"
else
  echo "  ⚠ models.json not found, skipping (will be created by openclaw)"
fi

# 6. Update openclaw.json
echo "[6/8] Updating openclaw.json..."
python3 -c "
import json
p='$OPENCLAW_DIR/openclaw.json'
with open(p) as f: d=json.load(f)
if 'models' not in d: d['models']={'providers':{}}
if 'providers' not in d['models']: d['models']['providers']={}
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
"
echo "  ✓ openclaw.json updated"

# 7. Update auth-profiles.json
echo "[7/8] Updating auth-profiles.json..."
if [ -f "$AGENT_DIR/auth-profiles.json" ]; then
  python3 -c "
import json
p='$AGENT_DIR/auth-profiles.json'
with open(p) as f: d=json.load(f)
d['profiles']['ollama:local']={'type':'token','provider':'ollama','token':'ollama-local'}
with open(p,'w') as f: json.dump(d,f,indent=2)
"
  echo "  ✓ auth-profiles.json updated"
else
  echo "  ⚠ auth-profiles.json not found, skipping"
fi

# 8. Enable plugins and restart
echo "[8/8] Enabling plugins and restarting..."
openclaw plugins enable ollama 2>/dev/null && echo "  ✓ ollama plugin enabled" || echo "  ⚠ could not enable ollama plugin"
openclaw plugins enable telegram 2>/dev/null && echo "  ✓ telegram plugin enabled" || echo "  ⚠ could not enable telegram plugin (ok if not using Telegram)"
openclaw gateway restart 2>/dev/null && echo "  ✓ gateway restarted" || echo "  ⚠ could not restart gateway"

echo ""
echo "🎉 Migration complete!"
echo ""
echo "Verify with:"
echo "  openclaw models status"
echo "  openclaw health"
echo ""
echo "To revert:"
echo "  cp $OPENCLAW_DIR/openclaw.json.bak $OPENCLAW_DIR/openclaw.json"
echo "  cp $AGENT_DIR/models.json.bak $AGENT_DIR/models.json"
echo "  cp $AGENT_DIR/auth-profiles.json.bak $AGENT_DIR/auth-profiles.json"
echo "  openclaw gateway restart"
