# aven-guard — Python Code Safety via AVEN Verification

**aven-guard is a Python SDK that checks Python source code for unsafe patterns before execution.**

It is the Python integration layer for [AVEN](https://github.com/roeeash/aven_lang) — a programming language built for AI agents. aven-guard lets you run the AVEN verifier against Python code, catching dangerous calls before they reach production.

---

## The Problem

AI-generated Python code can contain dangerous operations that are hard to catch at review time:

```python
# Generated code may include any of these:
eval(user_input)                    # executes arbitrary strings as code
exec(downloaded_payload)            # same, but statements
subprocess.run(["rm", "-rf", "/"])  # shell execution
os.remove("/etc/passwd")            # filesystem mutation
__import__("os").system("cmd")      # dynamic import + shell
```

A static linter can flag obvious cases, but struggles with aliasing, dynamic imports, and code that arrives as strings. aven-guard combines Python AST analysis with formal AVEN verification to give a structured, machine-readable pass/fail result.

---

## How It Works

```
Python source
     │
     ▼
PythonToAVENBridge          (AST walker — detects dangerous patterns)
     │
     │  Clean code? ──────► pass=True  (AVEN engine not called)
     │
     │  Violations found?
     ▼
AVEN @uncertain annotations  (e.g. "@uncertain 3" for line 3)
     │
     ▼
AVENExecutionEngine          (spawns `aven verify`, parses JSON output)
     │
     ▼
Structured result dict
  { "pass": False, "violations": [...] }
```

The bridge walks the Python AST and converts dangerous calls into AVEN `@uncertain` annotations. The AVEN engine rejects any file containing `@uncertain`. Clean code short-circuits without touching the engine at all.

---

## Requirements

| Component | Requirement |
|---|---|
| Python | >= 3.8 (zero external runtime dependencies) |
| `aven` binary | Built from [roeeash/aven_lang](https://github.com/roeeash/aven_lang) |
| Rust toolchain | rustc 1.70+, cargo (to build the aven binary) |

---

## Quick Start

### 1. Build the `aven` binary

```bash
git clone https://github.com/roeeash/aven_lang
cd aven_lang
cargo build --release
export AVEN_BINARY="$(pwd)/target/release/aven"
```

### 2. Install aven-guard

```bash
git clone https://github.com/roeeash/aven_guard
cd aven_guard
python3 -m venv .venv && source .venv/bin/activate
pip install -e .
```

### 3. Check a file

```bash
# This file contains eval(user_input) — should fail
aven-guard check demo/uncertain.py
# PASS  ← user_input is assigned "2 + 2" on the previous line; bridge resolves it statically

# This file contains subprocess.run([...]) — should fail
aven-guard check demo/capability_violation.py
# FAIL
#   stage: capability — message: dangerous pattern detected: subprocess:exec at line 3

# Clean code
aven-guard check demo/clean.py
# PASS
```

---

## What Gets Flagged

### `eval` / `exec` — smart literal analysis

aven-guard does **not** blindly flag every `eval()`. It resolves the argument statically:

| Code | Result | Reason |
|---|---|---|
| `eval("1+1")` | PASS | Literal string, inner code is clean |
| `user_input = "2+2"; eval(user_input)` | PASS | Single-assignment literal, resolved transitively |
| `other = "2+2"; x = other; eval(x)` | PASS | Transitive name resolution, still clean |
| `eval(user_input)` *(no assignment)* | FAIL | Argument unresolvable — uncertain |
| `eval(some_function())` | FAIL | Dynamic argument |
| `eval("os.remove('/x')")` | FAIL | Inner code contains a dangerous call |
| `eval("def broken(")` | FAIL | Inner string is invalid Python |
| `compile(...)` | FAIL | No static fast-path — always uncertain |
| `__import__(...)` | FAIL | No static fast-path — always uncertain |

### `subprocess` — capability violation

```python
import subprocess
subprocess.run(["ls"])          # FAIL — exec capability
subprocess.Popen(["ls"])        # FAIL
subprocess.check_output(["ls"]) # FAIL

import subprocess as sp
sp.run(["ls"])                  # FAIL — alias resolved

from subprocess import run
run(["ls"])                     # FAIL — from-import resolved
```

### `os` filesystem mutations — capability violation

```python
import os
os.remove("/tmp/x")    # FAIL — write capability
os.system("cmd")       # FAIL — exec capability
os.chmod("/x", 0o777)  # FAIL
os.mkdir("/x")         # FAIL

import os as o
o.remove("/x")         # FAIL — alias resolved

from os import remove
remove("/x")           # FAIL — from-import resolved
```

---

## Python API

### High-level: check Python source

```python
from aven_guard._check import check_python_source

# Clean code
result = check_python_source("x = 1 + 2\nprint(x)")
print(result["pass"])        # True
print(result["violations"])  # []

# eval with a clean literal — passes
result = check_python_source("eval('1+1')")
print(result["pass"])        # True

# eval with a variable resolved to a clean literal — passes
result = check_python_source("cmd = '1+1'\neval(cmd)")
print(result["pass"])        # True

# Dynamic eval — fails
result = check_python_source("eval(user_input)")
print(result["pass"])        # False
print(result["violations"])
# [{"line": 1, "col": 0, "check": "uncertainty", "stage": "uncertainty",
#   "message": "dangerous pattern detected: eval/exec at line 1"}]

# Capability violation
result = check_python_source("import os\nos.remove('/tmp/x')")
print(result["violations"][0]["check"])  # "capability"
```

### CLI

```bash
# Check a file
aven-guard check path/to/file.py

# Check inline source
aven-guard check --lang python --source "eval(user_input)"
# FAIL

# JSON output
aven-guard check path/to/file.py --json
# {"file": "path/to/file.py", "pass": false, "errors": [...], "violations": [...]}
```

---

## Output Format

```python
{
    "file": "<source>",          # file path or "<source>" for inline
    "pass": False,               # True = all checks passed
    "errors": [
        {
            "line": 3,           # 1-indexed line in Python source
            "col": 0,            # 0-indexed column
            "check": "capability",       # violation category
            "stage": "capability",       # same as check
            "message": "dangerous pattern detected: subprocess:exec at line 3"
        }
    ],
    "violations": [...]          # alias of errors
}
```

### Violation categories

| `check` | Trigger |
|---|---|
| `"uncertainty"` | `eval`/`exec` with unresolvable argument; `compile`; `__import__` |
| `"capability"` | `subprocess.*` or `os.*` dangerous call |
| `"parse"` | Python syntax error in source |
| `"process"` | AVEN binary execution error |
| `"timeout"` | `aven verify` took > 5 seconds |

---

## Running the Tests

```bash
export AVEN_BINARY="/path/to/aven/target/release/aven"
source .venv/bin/activate
python3 -m unittest tests.test_python_bridge -v
```

---

## Relationship to AVEN

aven-guard is the Python integration layer for the [AVEN language](https://github.com/roeeash/aven_lang). AVEN is a programming language designed for AI agents — it has `@uncertain` as a first-class AST node that signals "this expression needs review before deployment." aven-guard translates Python's dangerous patterns into AVEN's `@uncertain` annotations and delegates the final pass/fail decision to the AVEN verifier.

You do not need to know or write AVEN to use aven-guard — the translation is fully automatic.

---

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).
