#!/usr/bin/env bash
#
# init-pipeline.sh - Initialize a new multi-agent pipeline
#
# Usage:
#   ./init-pipeline.sh "Story description"
#
# This script:
# 1. Creates a new pipeline ID
# 2. Initializes bmad/status.json
# 3. Kicks off Stage 1 (Codex planning)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${PROJECT_ROOT:-$(dirname "$SCRIPT_DIR")}"
BMAD_DIR="$PROJECT_ROOT/bmad"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log() {
    echo -e "${BLUE}[$(date '+%H:%M:%S')]${NC} $*"
}

success() {
    echo -e "${GREEN}✓${NC} $*"
}

warn() {
    echo -e "${YELLOW}⚠${NC} $*"
}

error() {
    echo -e "${RED}✗${NC} $*" >&2
}

check_dependencies() {
    local missing=()
    
    command -v codex &> /dev/null || missing+=("codex")
    command -v claude &> /dev/null || missing+=("claude")
    command -v python3 &> /dev/null || missing+=("python3")
    command -v jq &> /dev/null || missing+=("jq")
    command -v curl &> /dev/null || missing+=("curl")
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        error "Missing dependencies: ${missing[*]}"
        echo ""
        echo "Install them with:"
        echo "  npm install -g @openai/codex  # for codex"
        echo "  brew install jq               # for jq"
        exit 1
    fi
    
    success "All dependencies found"
}

check_environment() {
    local missing=()
    
    [[ -z "${N8N_WEBHOOK_URL:-}" ]] && missing+=("N8N_WEBHOOK_URL")
    [[ -z "${GEMINI_API_KEY:-}" ]] && missing+=("GEMINI_API_KEY")
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        warn "Missing environment variables: ${missing[*]}"
        echo "The pipeline may not work fully without these."
        echo ""
        read -p "Continue anyway? (y/N) " -n 1 -r
        echo
        [[ ! $REPLY =~ ^[Yy]$ ]] && exit 1
    else
        success "Environment variables configured"
    fi
}

init_pipeline() {
    local description="${1:-}"
    
    if [[ -z "$description" ]]; then
        error "Usage: $0 \"Story description\""
        exit 1
    fi
    
    # Generate pipeline ID
    local pipeline_id
    pipeline_id="pipeline-$(date +%Y%m%d-%H%M%S)-$(head -c 4 /dev/urandom | xxd -p)"
    
    log "Initializing pipeline: $pipeline_id"
    
    # Create bmad directory
    mkdir -p "$BMAD_DIR"
    
    # Initialize status file
    local timestamp
    timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    
    cat > "$BMAD_DIR/status.json" << EOF
{
  "pipeline_id": "$pipeline_id",
  "description": "$description",
  "current_stage": "initializing",
  "stages": {
    "01_planning": {"status": "pending", "agent": null},
    "02_validation": {"status": "pending", "agent": null},
    "03_development": {"status": "pending", "agent": null},
    "04_review": {"status": "pending", "agent": null}
  },
  "project_root": "$PROJECT_ROOT",
  "created_at": "$timestamp"
}
EOF
    
    success "Pipeline initialized"
    echo ""
    log "Pipeline ID: $pipeline_id"
    log "Status file: $BMAD_DIR/status.json"
    echo ""
    
    # Start Stage 1
    log "Starting Stage 1: Codex Planning..."
    echo ""
    
    if [[ -x "$SCRIPT_DIR/trigger-codex.sh" ]]; then
        "$SCRIPT_DIR/trigger-codex.sh" plan "$description"
    else
        error "trigger-codex.sh not found or not executable"
        echo ""
        echo "Run manually:"
        echo "  ./scripts/trigger-codex.sh plan \"$description\""
        exit 1
    fi
}

# Main
echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║         Multi-Agent Pipeline Orchestrator v1.0               ║"
echo "║   Codex → Gemini → Claude Code → Review                      ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

check_dependencies
check_environment

init_pipeline "$@"
