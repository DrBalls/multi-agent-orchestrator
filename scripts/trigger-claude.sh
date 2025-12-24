#!/usr/bin/env bash
#
# trigger-claude.sh - Trigger Claude Code for development tasks
#
# Usage:
#   ./trigger-claude.sh implement
#
# This script is typically called by n8n after Gemini validates the story.
# Claude Code's SubagentStop hook will POST back to n8n when complete.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${PROJECT_ROOT:-$(dirname "$SCRIPT_DIR")}"
BMAD_DIR="$PROJECT_ROOT/bmad"
N8N_WEBHOOK_URL="${N8N_WEBHOOK_URL:-http://localhost:5678/webhook/multi-agent}"

log() {
    echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] [trigger-claude] $*" >&2
}

update_status() {
    local stage="$1"
    local status="$2"
    local agent="${3:-claude_code}"
    
    local status_file="$BMAD_DIR/status.json"
    local timestamp
    timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    
    if [[ -f "$status_file" ]]; then
        # Update existing status file
        jq --arg stage "$stage" \
           --arg status "$status" \
           --arg agent "$agent" \
           --arg ts "$timestamp" \
           '.current_stage = $stage | 
            .stages[$stage] = {
                "status": $status,
                "agent": $agent,
                "timestamp": $ts
            }' "$status_file" > "${status_file}.tmp" && mv "${status_file}.tmp" "$status_file"
    else
        # Create new status file
        mkdir -p "$BMAD_DIR"
        cat > "$status_file" << EOF
{
  "pipeline_id": "$(uuidgen 2>/dev/null || echo "pipeline-$(date +%s)")",
  "current_stage": "$stage",
  "stages": {
    "$stage": {
      "status": "$status",
      "agent": "$agent",
      "timestamp": "$timestamp"
    }
  },
  "project_root": "$PROJECT_ROOT",
  "created_at": "$timestamp"
}
EOF
    fi
}

do_implement() {
    log "Starting Claude Code implementation stage..."
    
    # Read the validated story plan
    local plan_file="$BMAD_DIR/01_plan.json"
    local validation_file="$BMAD_DIR/02_validation.json"
    
    if [[ ! -f "$plan_file" ]]; then
        log "Error: Plan file not found at $plan_file"
        exit 1
    fi
    
    if [[ ! -f "$validation_file" ]]; then
        log "Error: Validation file not found at $validation_file"
        exit 1
    fi
    
    # Check if story was validated
    local validated
    validated=$(jq -r '.validated // false' "$validation_file")
    if [[ "$validated" != "true" ]]; then
        log "Error: Story was not validated. Cannot proceed with implementation."
        exit 1
    fi
    
    # Update status to in_progress
    update_status "03_development" "in_progress" "claude_code"
    
    # Build the implementation prompt
    local plan_content
    plan_content=$(cat "$plan_file")
    
    local prompt
    prompt=$(cat << 'PROMPT_EOF'
You are implementing a story as part of a BMAD-METHOD pipeline.

## Story Plan
%PLAN%

## Your Task

1. Implement the story according to the acceptance criteria
2. Write clean, well-documented code
3. Include appropriate tests
4. When complete, create bmad/03_implementation.json with this structure:

{
  "implementation_id": "unique-id",
  "completed_at": "ISO8601 timestamp",
  "implemented_by": "claude_code",
  "complete": true,
  "files_created": ["list of new files"],
  "files_modified": ["list of modified files"],
  "tests_added": ["list of test files"],
  "summary": "Brief implementation summary",
  "notes": ["Any important notes"]
}

3. Ensure all tests pass before marking complete

Begin implementation now.
PROMPT_EOF
)
    
    # Substitute the plan content
    prompt="${prompt//%PLAN%/$plan_content}"
    
    log "Launching Claude Code..."
    
    # Run Claude Code with the implementation prompt
    # The SubagentStop hook will automatically notify n8n when done
    cd "$PROJECT_ROOT"
    
    # Use claude with print mode for headless execution
    # The -p flag runs in print mode (non-interactive)
    # --allowedTools specifies which tools Claude can use
    if command -v claude &> /dev/null; then
        claude -p "$prompt" \
            --allowedTools "Write,Edit,Bash,Read" \
            2>&1 | tee "$BMAD_DIR/claude_output.log"
        
        log "Claude Code execution completed"
        
        # Check if implementation file was created
        if [[ -f "$BMAD_DIR/03_implementation.json" ]]; then
            log "Implementation file created successfully"
            update_status "03_development" "complete" "claude_code"
        else
            log "Warning: Implementation file not found"
        fi
    else
        log "Error: Claude Code CLI not found. Please install it first."
        log "See: https://docs.claude.com/en/docs/claude-code"
        exit 1
    fi
}

# Main entry point
case "${1:-}" in
    implement)
        shift
        do_implement "$@"
        ;;
    *)
        echo "Usage: $0 implement" >&2
        echo ""
        echo "Triggers Claude Code to implement the validated story."
        echo "Requires bmad/01_plan.json and bmad/02_validation.json to exist."
        exit 1
        ;;
esac
