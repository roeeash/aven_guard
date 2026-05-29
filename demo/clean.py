# AVEN_GUARD: verified
AVEN_CAPS = ["io"]

import tempfile

def main():
    with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=True) as f:
        f.write("hello from clean.py\n")
        f.flush()
        f.seek(0)
        print(f.read(), end="")

if __name__ == "__main__":
    main()
