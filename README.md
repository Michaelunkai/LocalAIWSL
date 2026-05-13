# LocalAIWSL

A human-readable guide for the local AI workstation installer at:

```text
F:\study\projects\ai\LocalAIWSL
```

## What this project does

This project contains a single main installer, `a.sh`, whose purpose is to set up a strong local uncensored/coding LLM environment on the user's Windows + WSL2 machine with an NVIDIA RTX 5080-class GPU.

When run successfully, it should give you:

- A CUDA-enabled `llama.cpp` build inside WSL.
- A primary uncensored/coding GGUF model downloaded to `C:\Models`.
- A fallback Hermes GGUF model downloaded to `C:\Models`.
- An OpenAI-compatible local API server at `http://127.0.0.1:8080`.
- A local interactive CLI chat interface.
- A local agent wrapper with file, shell, PowerShell, Python, and web-fetch tools.
- Timestamped reports proving what was installed and tested.

## The only command you normally run

Open WSL Ubuntu and run:

```bash
bash /mnt/f/study/projects/ai/LocalAIWSL/a.sh
```

That is the main one-liner. Do not copy pieces of the script manually unless you are debugging the script itself.

## Where things live

Project source:

```text
F:\study\projects\ai\LocalAIWSL
/mnt/f/study/projects/ai/LocalAIWSL
```

Generated Windows-visible runtime files after install:

```text
C:\Models
C:\llama-cpp
C:\local-uncensored-llm
```

Generated WSL build/cache files after install:

```text
~/.cache/local-uncensored-llm-work
~/.local/share/local-uncensored-llm-work
/tmp/local-uncensored-llm-work-<user>
```

The script intentionally keeps compiler/build work on WSL ext4 storage, not on `F:` or `C:`, because Python virtual environments and CMake builds are more reliable there.

## Before running

Recommended conditions:

1. Use WSL2 Ubuntu.
2. Make sure Windows NVIDIA drivers support WSL GPU access.
3. Open an interactive WSL terminal so `sudo` can ask for your password if needed.
4. Have enough disk space for CUDA/build dependencies and GGUF models.
5. Expect the first run to take time because it may install packages, build `llama.cpp`, and download models.

Quick GPU check before running, optional:

```bash
nvidia-smi
```

If `nvidia-smi` is not found or cannot see your GPU, fix Windows NVIDIA/WSL driver support first.

## What happens during the run

The script performs these stages:

1. Checks sudo/root/interactivity.
2. Installs missing Ubuntu prerequisites.
3. Captures WSL and Windows hardware evidence.
4. Ensures CUDA/nvcc is available.
5. Creates or reuses a Python virtual environment for Hugging Face downloads.
6. Scans GPU/VRAM and warns about mismatches.
7. Clones or reuses `llama.cpp`.
8. Builds `llama-server` and `llama-cli` with CUDA support.
9. Downloads/resumes the primary and fallback models.
10. Writes launchers into `C:\llama-cpp`.
11. Starts the local server.
12. Verifies API, coding, reasoning, JSON, CLI, and VRAM behavior.
13. Writes a final report.
14. Prints the exact PowerShell commands to use later.

## How to use it after a successful install

### Open the interactive local AI CLI from PowerShell

After the installer succeeds, paste this in PowerShell:

```powershell
wsl.exe bash -lc "bash '/mnt/c/llama-cpp/run-ai-chat.sh'"
```

### Start the server manually from PowerShell

If the server is not already running:

```powershell
wsl.exe bash -lc "bash '/mnt/c/llama-cpp/run-llama-server.sh'"
```

### Ask one prompt from WSL

```bash
bash /mnt/c/llama-cpp/run-ai-chat.sh --prompt "Say READY in one word."
```

### Smoke test the CLI from WSL

```bash
bash /mnt/c/llama-cpp/run-ai-chat.sh --smoke
```

### Query the OpenAI-compatible API directly

```bash
curl http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"local-uncensored-agent","messages":[{"role":"user","content":"Say READY"}],"max_tokens":20}'
```

## CLI tool shortcuts

Inside the generated interactive CLI, you can type:

```text
/ls F:\
/read F:\some\file.txt
/write F:\some\file.txt hello
/shell uname -a
/ps Get-ComputerInfo | Select-Object OsName,OsVersion
/py print(2 + 2)
/web https://example.com
```

Natural language can also trigger tools, but the slash commands are deterministic and easier to verify.

## Useful environment variables

You can customize behavior by prefixing the install command:

```bash
KEEP_SERVER_RUNNING=1 bash /mnt/f/study/projects/ai/LocalAIWSL/a.sh
```

Common options:

- `HOST=127.0.0.1` — server bind host.
- `PORT=8080` — server port.
- `THREADS=12` — CPU thread count for llama.cpp.
- `NGL=999` — GPU offload layers.
- `CTX_PRIMARY=8192` — primary model context.
- `CTX_FALLBACK=16384` — fallback context.
- `KEEP_SERVER_RUNNING=1` — leave server running after verification.
- `FORCE_REBUILD=1` — rebuild llama.cpp.
- `UPDATE_LLAMA=1` — update the llama.cpp checkout.
- `FORCE_REDOWNLOAD=1` — redownload model files.
- `SKIP_WINDOWS_BEST_EFFORT=1` — skip Windows PowerShell evidence collection.
- `LINUX_WORK_ROOT=/path/on/ext4` — override the WSL build/cache root.

## Static checks for agents/developers

From the project root:

```bash
cd /mnt/f/study/projects/ai/LocalAIWSL
bash -n a.sh
python3 - <<'PY'
from pathlib import Path
root = Path('.').resolve()
assert (root/'a.sh').is_file()
assert (root/'MISSION.md').is_file()
assert (root/'README.md').is_file()
text = (root/'a.sh').read_text()
assert '/mnt/f/study/projects/ai/LocalAIWSL/a.sh' in text
assert '/mnt/f/study/projects/ai/LocalAIWSL/a.sh' not in text
print('STATIC_PROJECT_CHECK_OK')
PY
```

These checks confirm syntax and project-path consistency. They intentionally do not run the full installer.

## Important truth

This project is powerful, but it is not magic:

- A 16GB local model cannot honestly guarantee the same ability as every frontier cloud model.
- Long context, speed, and model quality always trade off against VRAM.
- The installer can verify actual local operation, but it cannot safely force Windows driver installation or reboot your PC from WSL.
- The generated model is uncensored/less-refusal-oriented, not automatically factual or safe.

## GitHub

This folder is intended to be a public GitHub repository. The repository history should include the installer, this README, the mission document, and validation helper files only — not downloaded models, builds, logs, or private machine artifacts.
