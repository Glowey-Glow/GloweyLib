"""The standalone settings window fits the screen (Host MINOR 17): every plugin loaded through the
standalone harness (E:/daylight/standalone-harness, or GLOWEY_HARNESS) with real anchor geometry,
then tests/fit.lua. python -I tests/fitcheck.py (exit 1 if a check fails)."""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
HARNESS = os.environ.get("GLOWEY_HARNESS", r"E:/daylight/standalone-harness")
out = subprocess.run([sys.executable, "-I", os.path.join(HARNESS, "run_all.py"), "--real", "--check", os.path.join(HERE, "fit.lua")],
                     capture_output=True, text=True, encoding="utf-8", errors="replace").stdout
line = next((l for l in out.splitlines() if l.startswith("check: ")), "check: (none)\n" + out[-2000:])
print("fit " + line[7:])
sys.exit(0 if re.match(r"check: \d+ checks, 0 failed", line) else 1)
