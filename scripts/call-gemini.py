#!/usr/bin/env python3
"""
call-gemini.py - Call Gemini API for story validation and code review

Usage:
    python3 call-gemini.py validate
    python3 call-gemini.py review

Environment:
    GEMINI_API_KEY - Google AI API key
    PROJECT_ROOT - Project root directory
    N8N_WEBHOOK_URL - n8n webhook to notify on completion
"""

import json
import os
import sys
import requests
from datetime import datetime
from pathlib import Path

# Configuration
GEMINI_API_KEY = os.environ.get("GEMINI_API_KEY", "")
GEMINI_MODEL = os.environ.get("GEMINI_MODEL", "gemini-2.5-flash")
PROJECT_ROOT = Path(os.environ.get("PROJECT_ROOT", os.getcwd()))
BMAD_DIR = PROJECT_ROOT / "bmad"
N8N_WEBHOOK_URL = os.environ.get("N8N_WEBHOOK_URL", "http://localhost:5678/webhook/multi-agent")
GEMINI_API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{GEMINI_MODEL}:generateContent"

def log(message: str):
    """Log message to stderr."""
    timestamp = datetime.utcnow().isoformat()
    print(f"[{timestamp}] [call-gemini] {message}", file=sys.stderr)

def notify_n8n(stage: str, status: str, result: str = ""):
    """Notify n8n webhook of completion."""
    try:
        response = requests.post(
            N8N_WEBHOOK_URL,
            json={
                "event": "stage_complete",
                "timestamp": datetime.utcnow().isoformat(),
                "project_root": str(PROJECT_ROOT),
                "agent": "gemini",
                "payload": {
                    "stage": stage,
                    "status": status,
                    "result": result
                }
            },
            headers={"Content-Type": "application/json"},
            timeout=30
        )
        log(f"n8n notified: {response.status_code}")
    except Exception as e:
        log(f"Failed to notify n8n: {e}")

def call_gemini(prompt: str, json_mode: bool = True) -> dict:
    """Call Gemini API and return response."""
    if not GEMINI_API_KEY:
        raise ValueError("GEMINI_API_KEY environment variable not set")
    
    headers = {
        "Content-Type": "application/json",
        "x-goog-api-key": GEMINI_API_KEY
    }
    
    request_body = {
        "contents": [
            {
                "role": "user",
                "parts": [{"text": prompt}]
            }
        ]
    }
    
    # Request JSON output format if needed
    if json_mode:
        request_body["generationConfig"] = {
            "responseMimeType": "application/json"
        }
    
    response = requests.post(
        GEMINI_API_URL,
        headers=headers,
        json=request_body,
        timeout=120
    )
    
    if response.status_code != 200:
        log(f"Gemini API error: {response.status_code} - {response.text}")
        raise Exception(f"Gemini API error: {response.status_code}")
    
    result = response.json()
    
    # Extract text from response
    try:
        text = result["candidates"][0]["content"]["parts"][0]["text"]
        if json_mode:
            return json.loads(text)
        return {"text": text}
    except (KeyError, IndexError, json.JSONDecodeError) as e:
        log(f"Failed to parse Gemini response: {e}")
        raise

def validate_story():
    """Validate a story plan against BMAD criteria."""
    log("Starting story validation...")
    
    # Read the plan
    plan_file = BMAD_DIR / "01_plan.json"
    if not plan_file.exists():
        log("Plan file not found")
        notify_n8n("02_validation", "failed", "Plan file not found")
        return False
    
    with open(plan_file) as f:
        plan = json.load(f)
    
    prompt = f"""You are a BMAD-METHOD story validator. Analyze this story plan and validate it.

Story Plan:
{json.dumps(plan, indent=2)}

Validation Criteria:
1. Clear and specific acceptance criteria
2. Technical requirements are achievable
3. Complexity estimate is reasonable
4. Dependencies are identified
5. Story follows INVEST principles (Independent, Negotiable, Valuable, Estimable, Small, Testable)

Respond with this JSON structure:
{{
  "validation_id": "unique-id",
  "validated_at": "{datetime.utcnow().isoformat()}",
  "validated_by": "gemini",
  "validated": true or false,
  "criteria_results": {{
    "acceptance_criteria_clear": {{"passed": true/false, "notes": "..."}},
    "technical_feasibility": {{"passed": true/false, "notes": "..."}},
    "complexity_reasonable": {{"passed": true/false, "notes": "..."}},
    "dependencies_identified": {{"passed": true/false, "notes": "..."}},
    "invest_principles": {{"passed": true/false, "notes": "..."}}
  }},
  "overall_score": 1-10,
  "summary": "Overall validation summary",
  "recommendations": ["Recommendation 1", "Recommendation 2"]
}}"""

    try:
        result = call_gemini(prompt, json_mode=True)
        
        # Ensure required fields
        result["validation_id"] = result.get("validation_id", f"val-{datetime.utcnow().strftime('%Y%m%d%H%M%S')}")
        result["validated_at"] = datetime.utcnow().isoformat()
        result["validated_by"] = "gemini"
        
        # Write validation result
        BMAD_DIR.mkdir(parents=True, exist_ok=True)
        with open(BMAD_DIR / "02_validation.json", "w") as f:
            json.dump(result, f, indent=2)
        
        validated = result.get("validated", False)
        log(f"Validation complete: {'PASSED' if validated else 'FAILED'}")
        notify_n8n("02_validation", "complete", f"Validation: {'passed' if validated else 'failed'}")
        
        return validated
        
    except Exception as e:
        log(f"Validation failed: {e}")
        notify_n8n("02_validation", "failed", str(e))
        return False

def review_code():
    """Review code implementation."""
    log("Starting code review...")
    
    # Read implementation details
    impl_file = BMAD_DIR / "03_implementation.json"
    impl_context = {}
    if impl_file.exists():
        with open(impl_file) as f:
            impl_context = json.load(f)
    
    # Gather code files to review
    # In a real implementation, you'd read actual code files
    files_to_review = impl_context.get("files_modified", [])
    
    prompt = f"""You are a senior code reviewer following BMAD-METHOD best practices.

Implementation Context:
{json.dumps(impl_context, indent=2)}

Files Modified: {files_to_review if files_to_review else "Not specified"}

Perform a thorough code review analyzing:
1. Code quality and clean code principles
2. Security vulnerabilities
3. Performance considerations
4. Error handling
5. Test coverage adequacy
6. Documentation quality

Respond with this JSON structure:
{{
  "review_id": "unique-id",
  "reviewed_at": "{datetime.utcnow().isoformat()}",
  "reviewed_by": "gemini",
  "overall_status": "approved" or "changes_requested" or "rejected",
  "categories": {{
    "code_quality": {{"score": 1-10, "comments": ["..."]}},
    "security": {{"score": 1-10, "comments": ["..."]}},
    "performance": {{"score": 1-10, "comments": ["..."]}},
    "error_handling": {{"score": 1-10, "comments": ["..."]}},
    "tests": {{"score": 1-10, "comments": ["..."]}},
    "documentation": {{"score": 1-10, "comments": ["..."]}}
  }},
  "overall_score": 1-10,
  "summary": "Overall review summary",
  "action_items": ["Item 1", "Item 2"],
  "approved": true or false
}}"""

    try:
        result = call_gemini(prompt, json_mode=True)
        
        # Ensure required fields
        result["review_id"] = result.get("review_id", f"rev-{datetime.utcnow().strftime('%Y%m%d%H%M%S')}")
        result["reviewed_at"] = datetime.utcnow().isoformat()
        result["reviewed_by"] = "gemini"
        
        # Write review result
        BMAD_DIR.mkdir(parents=True, exist_ok=True)
        with open(BMAD_DIR / "04_review.json", "w") as f:
            json.dump(result, f, indent=2)
        
        status = result.get("overall_status", "unknown")
        log(f"Review complete: {status}")
        notify_n8n("04_review", "complete", f"Review: {status}")
        
        return result.get("approved", False)
        
    except Exception as e:
        log(f"Review failed: {e}")
        notify_n8n("04_review", "failed", str(e))
        return False

def main():
    if len(sys.argv) < 2:
        print("Usage: python3 call-gemini.py {validate|review}")
        sys.exit(1)
    
    command = sys.argv[1]
    
    if command == "validate":
        success = validate_story()
        sys.exit(0 if success else 1)
    elif command == "review":
        success = review_code()
        sys.exit(0 if success else 1)
    else:
        print(f"Unknown command: {command}")
        print("Usage: python3 call-gemini.py {validate|review}")
        sys.exit(1)

if __name__ == "__main__":
    main()
