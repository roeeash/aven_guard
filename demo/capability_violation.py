# AVEN_GUARD: blocked — undeclared exec capability
import subprocess
result = subprocess.run(["echo", "hello"], capture_output=True, text=True)
print(result.stdout, end="")
