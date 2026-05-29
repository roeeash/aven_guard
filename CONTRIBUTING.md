## Requirements

- Python >= 3.8
- The `aven` binary from https://github.com/aven-lang/aven

## Setup

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -e .
export AVEN_BINARY=/path/to/aven
```

## Running tests

```bash
python3 -m unittest tests.test_python_bridge -v
```

## Filing issues

GitHub Issues on this repo.
