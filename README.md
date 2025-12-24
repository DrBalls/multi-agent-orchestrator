# Multi-Agent Orchestrator for YouTube Publication System

Automated pipeline that chains Codex → Gemini → Claude Code → Review stages using n8n as the orchestrator and Claude Code hooks as the trigger mechanism.

## Quick Start

### 1. Prerequisites

```bash
# Install required tools
npm install -g @openai/codex    # Codex CLI
pip install requests            # For Python scripts

# Verify installations
codex --version
claude --version
```

### 2. Environment Setup

```bash
# Create .env file in your project root
cat > .env << 'EOF'
# n8n Webhook URL
N8N_WEBHOOK_URL=http://localhost:5678/webhook/multi-agent

# OpenAI/Codex
OPENAI_API_KEY=sk-your-key-here

# Google Gemini
GEMINI_API_KEY=AIza-your-key-here

# Project settings
PROJECT_ROOT=/path/to/your/project
EOF

# Source the environment
source .env
export $(cut -d= -f1 .env)
```

### 3. Copy Files to Your Project

```bash
# Copy the orchestrator files to your project
cp -r .claude /path/to/your/project/
cp -r scripts /path/to/your/project/
cp -r bmad /path/to/your/project/
mkdir -p /path/to/your/project/bmad

# Make scripts executable
chmod +x /path/to/your/project/scripts/*.sh
```

### 4. Import n8n Workflow

1. Open n8n (http://localhost:5678)
2. Go to **Workflows** → **Import from File**
3. Select `n8n-workflows/multi-agent-pipeline.json`
4. Update the webhook URL and credentials
5. Activate the workflow

### 5. Test the Pipeline

```bash
cd /path/to/your/project

# Stage 1: Start with Codex planning
./scripts/trigger-codex.sh plan "Create a video upload component with retry logic and progress tracking"

# The rest happens automatically:
# - Codex creates bmad/01_plan.json → webhooks n8n
# - n8n calls Gemini to validate → bmad/02_validation.json
# - n8n triggers Claude Code → implementation → bmad/03_implementation.json
# - Claude Code hook webhooks n8n → triggers review
# - Review complete → bmad/04_review.json
```

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                              n8n ORCHESTRATOR                            │
│                                                                          │
│  Webhook ──▶ Router ──▶ ┌────────────────────────────────────────┐      │
│                         │  Stage 1: Codex Plan                    │      │
│                         │  Stage 2: Gemini Validate               │      │
│                         │  Stage 3: Claude Code Develop           │      │
│                         │  Stage 4: Codex/Gemini Review           │      │
│                         └────────────────────────────────────────┘      │
└─────────────────────────────────────────────────────────────────────────┘
                                     │
                    ┌────────────────┼────────────────┐
                    ▼                ▼                ▼
            bmad/01_plan.json  bmad/02_valid.json  bmad/03_impl.json
```

## BMAD Artifact Structure

```
bmad/
├── status.json           # Pipeline state tracking
├── 01_plan.json          # Story/epic definition (from Codex)
├── 02_validation.json    # Validation result (from Gemini)
├── 03_implementation.json # Implementation metadata (from Claude)
└── 04_review.json        # Code review (from Codex/Gemini)
```

## Claude Code Hooks

The `.claude/settings.json` configures hooks that fire when Claude Code completes tasks:

```json
{
  "hooks": {
    "SubagentStop": [{ "hooks": [{ "type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/orchestrate.py\" subagent_stop" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/orchestrate.py\" stop" }] }]
  }
}
```

The hook script (`orchestrate.py`) POSTs to n8n whenever Claude Code finishes, enabling automatic handoff to the next stage.

## Manual Stage Triggers

If you need to run stages manually:

```bash
# Stage 1: Codex Planning
./scripts/trigger-codex.sh plan "Your story description"

# Stage 2: Gemini Validation
python3 scripts/call-gemini.py validate

# Stage 3: Claude Code Development
./scripts/trigger-claude.sh implement

# Stage 4: Codex Review
./scripts/trigger-codex.sh review

# Stage 4 (alt): Gemini Review
python3 scripts/call-gemini.py review
```

## n8n Workflow Customization

### Using Gemini API Directly (Recommended for n8n)

The workflow includes an HTTP Request node that calls Gemini directly:

```json
{
  "url": "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
  "headers": { "x-goog-api-key": "{{ $env.GEMINI_API_KEY }}" },
  "body": {
    "contents": [{ "role": "user", "parts": [{ "text": "Your prompt here" }] }],
    "generationConfig": { "responseMimeType": "application/json" }
  }
}
```

### Using Execute Command (For Local Scripts)

For more complex logic, use Execute Command nodes:

```javascript
// In n8n Execute Command node
cd {{ $json.project_root }} && python3 scripts/call-gemini.py validate
```

## Troubleshooting

### Hooks Not Firing

1. Check `/hooks` in Claude Code to verify hooks are loaded
2. Restart Claude Code after changing `settings.json`
3. Run with `--debug` to see hook execution

### n8n Webhook Not Receiving

1. Check webhook URL is accessible
2. Verify n8n workflow is activated
3. Check n8n execution logs

### Gemini API Errors

```bash
# Test Gemini API directly
curl -X POST "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent" \
  -H "x-goog-api-key: $GEMINI_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"contents":[{"parts":[{"text":"Hello"}]}]}'
```

### Codex CLI Issues

```bash
# Check Codex auth
codex login status

# Run with verbose output
codex exec --json "test prompt" 2>&1
```

## Advanced: Alternative Architectures

### Option A: GitHub Actions + Agents

If your workflow is PR-centric, consider using GitHub Actions with the Codex GitHub integration:

```yaml
# .github/workflows/agent-pipeline.yml
on:
  pull_request:
    types: [opened, ready_for_review]

jobs:
  validate-and-review:
    runs-on: ubuntu-latest
    steps:
      - uses: openai/codex-action@v1
        with:
          task: "Review this PR for security and best practices"
```

### Option B: Pure CLI Orchestration

For simpler setups without n8n:

```bash
#!/bin/bash
# orchestrate.sh - Linear pipeline without n8n

./scripts/trigger-codex.sh plan "$1" && \
python3 scripts/call-gemini.py validate && \
./scripts/trigger-claude.sh implement && \
python3 scripts/call-gemini.py review

echo "Pipeline complete. Check bmad/ for results."
```

## BMAD-METHOD Integration Tips

1. **Artifact Gates**: Each stage checks the previous stage's artifact before proceeding
2. **Definition of Done**: Clear DoD in each prompt ensures quality gates
3. **Slug Tracking**: Use consistent IDs across artifacts for traceability
4. **Status File**: `bmad/status.json` tracks pipeline state for recovery

## Contributing

1. Test changes in isolation first
2. Follow the modular development pattern from n8n-workflow-craft
3. Update ARCHITECTURE.md for significant changes

## License

MIT - Use freely in your projects.
