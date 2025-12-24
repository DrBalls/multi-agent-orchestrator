#!/usr/bin/env bash
#
# trigger-codex.sh - Trigger Codex for various pipeline stages
#
# Usage:
#   ./trigger-codex.sh plan <story_description>
#   ./trigger-codex.sh review <code_path>
#
# Environment:
#   CODEX_API_KEY - OpenAI API key (optional if using ChatGPT auth)
#   PROJECT_ROOT - Project root directory
#   N8N_WEBHOOK_URL - n8n webhook to notify on completion

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${PROJECT_ROOT:-$(dirname "$SCRIPT_DIR")}"
BMAD_DIR="$PROJECT_ROOT/bmad"
N8N_WEBHOOK_URL="${N8N_WEBHOOK_URL:-http://localhost:5678/webhook/multi-agent}"

log() {
    echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] [trigger-codex] $*" >&2
}

notify_n8n() {
    local stage="$1"
    local status="$2"
    local result="${3:-}"
    
    curl -s -X POST "$N8N_WEBHOOK_URL" \
        -H "Content-Type: application/json" \
        -d "{
            \"event\": \"stage_complete\",
            \"timestamp\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\",
            \"project_root\": \"$PROJECT_ROOT\",
            \"agent\": \"codex\",
            \"payload\": {
                \"stage\": \"$stage\",
                \"status\": \"$status\",
                \"result\": \"$result\"
            }
        }" || log "Failed to notify n8n"
}

do_plan() {
    local description="${1:-}"
    
    if [[ -z "$description" ]]; then
        echo "Usage: $0 plan <story_description>" >&2
        exit 1
    fi
    
    log "Starting Codex planning stage..."
    
    # Create the planning prompt
    local prompt="You are a BMAD-METHOD story planner. Create a detailed story/epic definition.

Story Request: $description

Output a JSON file at bmad/01_plan.json with this structure:
{
  \"epic_id\": \"unique-id\",
  \"title\": \"Story title\",
  \"description\": \"Detailed description\",
  \"acceptance_criteria\": [\"Criterion 1\", \"Criterion 2\"],
  \"technical_requirements\": [\"Requirement 1\"],
  \"estimated_complexity\": \"low|medium|high\",
  \"dependencies\": [],
  \"created_at\": \"ISO8601 timestamp\",
  \"planned_by\": \"codex\"
}

Create the bmad directory if needed and write the plan file."

    mkdir -p "$BMAD_DIR"
    
    # Run Codex in headless mode
    # --full-auto allows file writes, --json gives structured output
    local output
    output=$(codex exec --full-auto --cd "$PROJECT_ROOT" "$prompt" 2>&1) || {
        log "Codex planning failed"
        notify_n8n "01_planning" "failed" "Codex execution failed"
        exit 1
    }
    
    # Check if plan file was created
    if [[ -f "$BMAD_DIR/01_plan.json" ]]; then
        log "Plan created successfully"
        notify_n8n "01_planning" "complete" "Plan created at bmad/01_plan.json"
    else
        log "Plan file not created"
        notify_n8n "01_planning" "failed" "Plan file not created"
        exit 1
    fi
}

do_review() {
    local code_path="${1:-$PROJECT_ROOT}"
    
    log "Starting Codex code review stage..."
    
    # Read the implementation details
    local impl_file="$BMAD_DIR/03_implementation.json"
    local impl_context=""
    if [[ -f "$impl_file" ]]; then
        impl_context="Implementation context: $(cat "$impl_file")"
    fi
    
    local prompt="You are a senior code reviewer following BMAD-METHOD practices.

Review the code changes in this project.

$impl_context

Analyze:
1. Code quality and best practices
2. Security considerations
3. Performance implications
4. Test coverage
5. Documentation completeness

Output a JSON file at bmad/04_review.json with this structure:
{
  \"review_id\": \"unique-id\",
  \"reviewed_at\": \"ISO8601 timestamp\",
  \"reviewed_by\": \"codex\",
  \"overall_status\": \"approved|changes_requested|rejected\",
  \"categories\": {
    \"code_quality\": {\"score\": 1-10, \"comments\": []},
    \"security\": {\"score\": 1-10, \"comments\": []},
    \"performance\": {\"score\": 1-10, \"comments\": []},
    \"tests\": {\"score\": 1-10, \"comments\": []},
    \"documentation\": {\"score\": 1-10, \"comments\": []}
  },
  \"summary\": \"Overall review summary\",
  \"action_items\": []
}"

    # Run Codex review
    local output
    output=$(codex exec --full-auto --cd "$PROJECT_ROOT" "$prompt" 2>&1) || {
        log "Codex review failed"
        notify_n8n "04_review" "failed" "Codex review failed"
        exit 1
    }
    
    if [[ -f "$BMAD_DIR/04_review.json" ]]; then
        log "Review completed successfully"
        
        # Check review status
        local status
        status=$(jq -r '.overall_status // "unknown"' "$BMAD_DIR/04_review.json")
        notify_n8n "04_review" "complete" "Review: $status"
    else
        log "Review file not created"
        notify_n8n "04_review" "failed" "Review file not created"
        exit 1
    fi
}

# Main entry point
case "${1:-}" in
    plan)
        shift
        do_plan "$@"
        ;;
    review)
        shift
        do_review "$@"
        ;;
    *)
        echo "Usage: $0 {plan|review} [args...]" >&2
        echo ""
        echo "Commands:"
        echo "  plan <description>  - Plan a new story/epic"
        echo "  review [path]       - Review code changes"
        exit 1
        ;;
esac
