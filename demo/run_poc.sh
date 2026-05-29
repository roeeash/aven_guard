#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export AVEN_BINARY="${REPO_ROOT}/seed/target/debug/aven"

# #7: TTY detection for colors
if [ -t 1 ]; then
    GREEN='\033[0;32m'
    RED='\033[0;31m'
    NC='\033[0m'
else
    GREEN=''
    RED=''
    NC=''
fi

run_scenario() {
    local label="$1"
    local aven_source="$2"
    local expect_pass="$3"   # "true" or "false"

    # #4: Pass source via environment variable to avoid heredoc injection
    export AVEN_SOURCE="${aven_source}"
    export REPO_ROOT AVEN_BINARY

    # #2, #3: Capture stderr separately and check exit codes
    local stderr_file result pass_val
    stderr_file=$(mktemp)

    result=$(python3 2>"$stderr_file" - <<'PYEOF'
import sys, os, json
sys.path.insert(0, os.environ['REPO_ROOT'])
from aven_guard._engine import AVENExecutionEngine
engine = AVENExecutionEngine(os.environ['AVEN_BINARY'])
r = engine.verify_source(os.environ['AVEN_SOURCE'])
print(json.dumps(r))
PYEOF
) || {
        local stderr_content
        stderr_content=$(cat "$stderr_file")
        printf "${RED}[FAIL]${NC} %s — Python execution failed:\n%s\n" "${label}" "${stderr_content}" >&2
        rm -f "$stderr_file"
        exit 1
    }
    rm -f "$stderr_file"

    pass_val=$(AVEN_RESULT="${result}" python3 -c "import json,os; r=json.loads(os.environ['AVEN_RESULT']); print(str(r['pass']).lower())")

    if [ "${pass_val}" = "${expect_pass}" ]; then
        printf "${GREEN}[PASS]${NC} %s\n" "${label}"
    else
        # #6: Send failure diagnostics to stderr
        printf "${RED}[FAIL]${NC} %s — unexpected result: %s\n" "${label}" "${result}" >&2
        exit 1
    fi

    if [ "${pass_val}" = "false" ]; then
        # #5: Print structured error info instead of raw dict
        AVEN_RESULT="${result}" python3 -c "import json,os; r=json.loads(os.environ['AVEN_RESULT']); [print('  stage:', e.get('stage','?'), '— message:', e.get('message','?')) for e in r.get('errors',[])]"
    fi
}

echo "=== aven-guard POC demo ==="
echo ""

run_scenario "clean code (should PASS)"                              "(+ 1 2)"         "true"
run_scenario "uncertain code (should FAIL)"                          "@uncertain 42"   "false"
# #1: Correct label — capability gating not yet in binary; @uncertain is proxy
run_scenario "capability violation (proxy via @uncertain — should FAIL)"   "@uncertain 99"   "false"

echo ""
echo "All scenarios produced expected results."
exit 0
