"""Runs every GloweyLib check: python -I tests/run.py (exit 1 if any fails)."""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CHECKS = ["minors.py", "modcheck.py", "hubcheck.py", "mixcheck.py", "fitcheck.py", "updatecheck.py"]

bad = []
for check in CHECKS:
    print("== " + check, flush=True)
    if subprocess.run([sys.executable, "-I", os.path.join(HERE, check)]).returncode != 0:
        bad.append(check)
print("%d checks, %d failed%s" % (len(CHECKS), len(bad), (": " + ", ".join(bad)) if bad else ""))
sys.exit(1 if bad else 0)
