#!/usr/bin/env python3
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
required = ["a.sh", "MISSION.md", "README.md", ".gitignore"]
for name in required:
    path = root / name
    if not path.is_file():
        raise SystemExit(f"missing required file: {path}")

script = (root / "a.sh").read_text(encoding="utf-8", errors="replace")
mission = (root / "MISSION.md").read_text(encoding="utf-8", errors="replace")
readme = (root / "README.md").read_text(encoding="utf-8", errors="replace")

new_path = "/mnt/f/study/projects/ai/LocalAIWSL/a.sh"
old_path = "/mnt/f" + "/downloads/local/a.sh"
if new_path not in script:
    raise SystemExit(f"script does not mention new run path: {new_path}")
for label, text in [("a.sh", script), ("MISSION.md", mission), ("README.md", readme)]:
    if old_path in text or "F:" + "\\downloads\\local" in text:
        raise SystemExit(f"stale old project path found in {label}")

checks = [
    "BlossomsAI/Qwen2.5-Coder-14B-Instruct-Uncensored-GGUF",
    "NousResearch/Hermes-3-Llama-3.1-8B-GGUF",
    "run-ai-chat.sh",
    "local-uncensored-agent",
    "READY_FROM_CLI",
    "command" ,
    "verification",
]
for needle in checks:
    if needle not in script:
        raise SystemExit(f"expected installer content missing: {needle}")

if "bash /mnt/f/study/projects/ai/LocalAIWSL/a.sh" not in readme:
    raise SystemExit("README is missing the final one-liner")
if "Non-negotiable future-agent contract" not in mission:
    raise SystemExit("MISSION.md is missing the future-agent contract")

print("STATIC_PROJECT_CHECK_OK")
