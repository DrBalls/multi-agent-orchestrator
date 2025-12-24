# Multi-Agent Orchestration Architecture for YouTube Publication System

## Overview

This system enables automatic handoff between AI agents (Codex, Claude Code, Gemini) using n8n as the central orchestrator. When one agent completes its task, a webhook triggers n8n to invoke the next agent in the pipeline.

```
┌─────────────────────────────────────────────────────────────────────────────────┐
│                              n8n ORCHESTRATOR                                    │
│                                                                                  │
│  ┌──────────────┐    ┌──────────────┐    ┌──────────────┐    ┌──────────────┐  │
│  │    CODEX     │───▶│    GEMINI    │───▶│   CLAUDE     │───▶│   REVIEW     │  │
│  │  Plan Story  │    │  Validate    │    │   Code Dev   │    │ Codex/Gemini │  │
│  └──────────────┘    └──────────────┘    └──────────────┘    └──────────────┘  │
│         │                   │                   │                   │           │
│         ▼                   ▼                   ▼                   ▼           │
│  bmad/01_plan.json   bmad/02_valid.json  bmad/03_code.json  bmad/04_review.json│
└─────────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
                              Git Repo (artifacts)
```

## BMAD-METHOD Integration

### Artifact Contract

Each stage produces a predictable artifact in the `bmad/` directory:

| Stage | Artifact | Purpose | Gate |
|-------|----------|---------|------|
| 01 | `bmad/01_plan.json` | Story/epic definition | Has required fields |
| 02 | `bmad/02_validation.json` | Story validation result | `validated: true` |
| 03 | `bmad/03_implementation.json` | Code implementation metadata | Tests pass |
| 04 | `bmad/04_review.json` | Code review feedback | `approved: true` |
| 05 | `bmad/status.json` | Pipeline state tracking | Current stage |

### Status Tracking (`bmad/status.json`)

```json
{
  "pipeline_id": "uuid",
  "current_stage": "03_development",
  "stages": {
    "01_planning": { "status": "complete", "agent": "codex", "completed_at": "ISO8601" },
    "02_validation": { "status": "complete", "agent": "gemini", "completed_at": "ISO8601" },
    "03_development": { "status": "in_progress", "agent": "claude", "started_at": "ISO8601" },
    "04_review": { "status": "pending", "agent": null }
  },
  "project_root": "/path/to/project",
  "created_at": "ISO8601"
}
```

## Agent Responsibilities

### 1. Codex (Planning)
- Creates epics and story definitions
- Uses `codex exec` for headless automation
- Outputs: `bmad/01_plan.json`

### 2. Gemini (Validation)
- Validates story against BMAD criteria
- Uses Gemini API `generateContent`
- Outputs: `bmad/02_validation.json`

### 3. Claude Code (Development)
- Implements the story
- Uses `SubagentStop` hook to trigger n8n
- Outputs: `bmad/03_implementation.json` + actual code

### 4. Codex/Gemini (Review)
- Reviews code quality, security, best practices
- Can be either agent based on configuration
- Outputs: `bmad/04_review.json`

## Trigger Flow

```
1. You manually trigger Stage 1 (Codex plans)
   └── Codex finishes → writes bmad/01_plan.json
       └── Script POSTs to n8n webhook

2. n8n receives webhook → triggers Stage 2 (Gemini validates)
   └── n8n calls Gemini API
       └── Gemini validates → n8n writes bmad/02_validation.json
           └── If valid, n8n triggers Stage 3

3. n8n triggers Stage 3 (Claude Code develops)
   └── n8n runs `claude -p "implement story..."` 
       └── Claude Code SubagentStop hook fires
           └── Hook script POSTs to n8n webhook

4. n8n receives webhook → triggers Stage 4 (Review)
   └── n8n calls Codex or Gemini for review
       └── Review complete → writes bmad/04_review.json
```

## Key Files

| File | Purpose |
|------|---------|
| `.claude/settings.json` | Claude Code hooks configuration |
| `.claude/hooks/orchestrate.py` | Hook script that POSTs to n8n |
| `scripts/trigger-codex.sh` | Trigger Codex via CLI |
| `scripts/call-gemini.py` | Call Gemini API for validation/review |
| `bmad/status.json` | Pipeline state |

## Environment Variables Required

```bash
# n8n
N8N_WEBHOOK_URL=https://your-n8n-instance.com/webhook/multi-agent

# OpenAI/Codex
OPENAI_API_KEY=sk-...

# Google/Gemini
GEMINI_API_KEY=AIza...

# Project
PROJECT_ROOT=/path/to/your/project
BMAD_DIR=$PROJECT_ROOT/bmad
```
