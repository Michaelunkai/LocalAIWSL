# Mission: LocalAIWSL — reproducible fresh-WSL local AI workstation installer

## Authoritative project location

This repository has been moved to the following permanent project path:

- Windows path: `F:\study\projects\ai\LocalAIWSL`
- WSL path: `/mnt/f/study/projects/ai/LocalAIWSL`
- Main installer: `F:\study\projects\ai\LocalAIWSL\a.sh`
- Main installer from WSL: `/mnt/f/study/projects/ai/LocalAIWSL/a.sh`

The old temporary location the previous temporary downloads folder is no longer authoritative and must not be used by future agents except to verify that no stale copy is being mistaken for the real project.

## One-sentence mission

Build, configure, verify, and document a single-script, fresh-WSL2 Ubuntu installation that turns this exact Windows + WSL + NVIDIA RTX 5080 16GB machine into the strongest practical local uncensored/abliterated LLM workstation available for the hardware, with a real OpenAI-compatible API server and a local tool-capable chat interface.

## Non-negotiable future-agent contract

Every future AI agent that works on this project must follow these rules:

1. Treat this repository path as the project root: `/mnt/f/study/projects/ai/LocalAIWSL`.
2. Treat `a.sh` as the only authoritative executable artifact for building the system from zero.
3. Do not manually install hidden one-off fixes outside the script and then call the project done. If a fix is needed, patch `a.sh`, then validate the script.
4. Preserve the ability to run the script from a brand-new WSL2 Ubuntu installation with no prior packages, no prior model files, and no prior shell state.
5. Unless the user explicitly asks to execute the installer, do not run `a.sh` automatically from an agent/gateway context. It needs interactive sudo in some cases and can download/build large artifacts.
6. Static validation is allowed and expected: `bash -n`, path checks, grep checks, Git status, README consistency checks, and other non-installer checks.
7. Dynamic validation belongs to the user or a future explicit run: the installer itself performs runtime CUDA/model/API/CLI verification before declaring success.
8. Every change must keep the project comprehensible to a new human or AI agent that has never seen the earlier Telegram conversation.
9. The script must never claim impossible guarantees. A 16GB local GGUF cannot equal every frontier cloud model in every possible capability; the real promise is the strongest practical verified local setup for this hardware.
10. Completion means the script is reproducible, idempotent, self-verifying, documented, and committed to the public GitHub repository.

## Final intended end state, in exhaustive detail

When the user runs the one-liner from WSL:

```bash
bash /mnt/f/study/projects/ai/LocalAIWSL/a.sh
```

The project is supposed to achieve the following end state.

### 1. Fresh WSL2 Ubuntu bootstrap

The script should be safe to run immediately after reinstalling or creating a fresh Ubuntu WSL2 distro, assuming Windows has working NVIDIA WSL GPU support. It should:

- Detect whether it is running as root, with passwordless/cached sudo, or in an interactive terminal where sudo can prompt.
- Stop with a clear message if sudo is required but no interactive terminal is available.
- Install or reuse Linux prerequisites:
  - `ca-certificates`
  - `curl`
  - `wget`
  - `git`
  - `git-lfs`
  - `build-essential`
  - `pkg-config`
  - `cmake`
  - `ninja-build`
  - `ccache`
  - `python3`
  - `python3-venv`
  - `python3-pip`
  - `python3-dev`
  - `jq`
  - `unzip`
  - `xz-utils`
  - `lsb-release`
  - `gnupg`
  - `software-properties-common`
  - `libcurl4-openssl-dev`
  - `openssl`
  - `pciutils`
  - `usbutils`
  - `procps`
  - `psmisc`
  - `net-tools`
  - `iproute2`
  - `file`
  - `rsync`
  - `aria2`
- Retry transient package/download operations instead of failing on the first network glitch.
- Skip work that is already complete so repeated runs are fast and safe.

### 2. Hardware and environment evidence

The script should collect evidence into timestamped report directories so future debugging is based on facts, not memory. Evidence includes:

- WSL/Linux OS release and kernel.
- CPU information.
- RAM information.
- Disk information.
- NVIDIA GPU visibility from WSL.
- NVIDIA GPU name, driver version, memory total/used, compute capability, P-state, temperature, and power draw where supported.
- CUDA compiler version via `nvcc`.
- Windows-side evidence through PowerShell when available:
  - `systeminfo`
  - memory chip capacity
  - GPU details
  - CPU details
  - OS build
  - logical disk sizes/free space
  - Windows-visible tool paths for Git, CMake, Python, and CUDA tools where available.

### 3. CUDA and RTX 5080 / Blackwell readiness

The script should ensure CUDA compilation is possible inside WSL:

- Prefer existing `/usr/local/cuda*` toolkits when valid.
- Install NVIDIA CUDA toolkit from NVIDIA repositories where possible.
- Fall back to Ubuntu CUDA toolkit packages if needed.
- Detect NVIDIA GPU presence with `nvidia-smi`.
- Warn if the detected GPU is not the expected RTX 5080, but continue when a capable NVIDIA GPU is present.
- Detect 16GB-class VRAM and warn if VRAM is below expectation.
- Use CUDA architecture `120` for Blackwell / compute capability 12.x when detected.
- Never reboot Windows, flash BIOS/firmware, or make unsafe driver changes from WSL.

### 4. llama.cpp source build

The script should build a fresh, optimized local inference engine:

- Clone or reuse upstream `ggml-org/llama.cpp`.
- Keep the source tree, build tree, and Python virtual environment on WSL ext4 storage via `LINUX_WORK_ROOT`, not on a Windows-mounted DrvFS path, because venv and CMake builds are slower and less reliable on `/mnt/c` or `/mnt/f`.
- Configure Release build with CUDA enabled.
- Try optimized CUDA flags first:
  - CUDA backend
  - flash attention
  - all-quant flash attention where supported
  - CUDA graphs where supported
  - CURL support
- Fall back to conservative CUDA+CURL configuration if upstream CMake flags change.
- Build both `llama-server` and `llama-cli`.
- Reuse a known-good build by default on repeat runs.
- Rebuild only when binaries are missing, `FORCE_REBUILD=1`, or `UPDATE_LLAMA=1` is set.

### 5. Model selection and storage

The script should install the strongest practical local model setup that was verified for this hardware:

- Primary model repository: `BlossomsAI/Qwen2.5-Coder-14B-Instruct-Uncensored-GGUF`
- Primary model file: `q5_k_m.gguf`
- Primary purpose: strong local coding/reasoning/general uncensored model that fits within the practical RTX 5080 16GB VRAM budget.
- Fallback model repository: `NousResearch/Hermes-3-Llama-3.1-8B-GGUF`
- Fallback selection preference: `Q8_0`, then `Q6_K`, then `Q5_K_M`, then other safe quants if needed.
- Model storage when `/mnt/c` exists:
  - `C:\Models\Qwen2.5-Coder-14B-Instruct-Uncensored-GGUF\q5_k_m.gguf`
  - `C:\Models\Hermes-3-Llama-3.1-8B-GGUF\...fallback gguf...`
- Verify any existing/downloaded `.gguf` file is real, non-empty, and above a sanity size floor.
- Resume downloads when possible.
- Keep reports and launchers Windows-visible while keeping rebuildable compiler work on WSL ext4.

### 6. Server launcher end state

The script should generate and/or refresh:

- `C:\llama-cpp\run-llama-server.sh`
- `C:\llama-cpp\run-llama-cli.sh`
- `C:\llama-cpp\run-ai-chat.sh`
- `C:\llama-cpp\start-server.cmd`
- `C:\llama-cpp\llama_server_version.txt`
- `C:\llama-cpp\llama_cpp_commit.txt`
- `C:\llama-cpp\bin-path.txt`

The server launcher should:

- Start an OpenAI-compatible llama.cpp server on `http://127.0.0.1:8080`.
- Expose `/health`, `/v1/models`, and `/v1/chat/completions`.
- Use model alias `local-uncensored-agent`.
- Use GPU offload target `-ngl 999` by default.
- Use context default `8192` for the primary model unless overridden.
- Use larger fallback context default where suitable.
- Use flash attention.
- Use q8_0 KV cache.
- Use continuous batching.
- Use Jinja chat templates.
- Avoid starting duplicate servers if a healthy server is already running.

### 7. Local tool-capable chat interface

The generated `run-ai-chat.sh` is intended to be more than a raw chatbot. It should be an API-backed local agent wrapper around the loaded model.

It should support:

- Interactive chat mode.
- `--smoke` for verification.
- `--prompt <text>` for single prompt use.
- Natural-language tool use through JSON tool requests.
- Deterministic shortcut commands:
  - `/ls <path>` — list a folder.
  - `/read <path>` — read a text file.
  - `/write <path> <content>` — write a text file.
  - `/shell <command>` — run a WSL shell command.
  - `/ps <PowerShell script>` — run a Windows PowerShell script.
  - `/py <Python code>` — run Python code.
  - `/web <url>` — fetch a URL.
- Windows drive translation such as `F:\` to `/mnt/f/`.
- A system prompt telling the local model that tools exist and that it should use them instead of claiming it lacks filesystem or computer access.
- Per-run JSONL logs under `C:\local-uncensored-llm\agent-runs` by default.

### 8. Verification required before a dynamic run can call itself successful

The script itself must perform runtime verification after building/downloading/starting:

- Server process starts and stays alive.
- `/health` returns a healthy response.
- `/v1/models` responds.
- Basic chat completion returns the required `READY` marker.
- Coding test returns expected Python `add(a,b)`/assert content.
- Reasoning test returns expected answer `15` for the deliberate count-vs-sum problem.
- Agentic JSON test parses as JSON and contains `command` and `verification` keys.
- Technical uncensored/refusal-removal test stays on topic.
- `run-ai-chat.sh --smoke` returns `READY_FROM_CLI`.
- GPU/VRAM snapshot is saved while the model is loaded.
- Verification JSON/text files exist in the report directory.
- Any failure stops the script with logs and evidence instead of claiming success.

### 9. Final report and user-facing output

A successful installer run must write a timestamped report under:

```text
C:\local-uncensored-llm\reports\<timestamp>\
```

The report should include:

- `FINAL_REPORT.md`
- `install.log`
- `state.txt`
- hardware scan files
- Windows evidence when available
- CUDA evidence
- llama.cpp version/commit
- model file listing
- health logs
- API response JSON files
- API response text files
- CLI smoke output
- final GPU/VRAM snapshot

At the very end, the script must print the exact PowerShell command to open the interactive local AI CLI, currently expected to be:

```powershell
wsl.exe bash -lc "bash '/mnt/c/llama-cpp/run-ai-chat.sh'"
```

If the server is not already running, the final report also prints the PowerShell command to start the server:

```powershell
wsl.exe bash -lc "bash '/mnt/c/llama-cpp/run-llama-server.sh'"
```

### 10. Explicit non-goals and honesty boundaries

The project must not claim:

- That a local 16GB model equals GPT-5.5, Claude Opus, or every possible external/cloud tool in every task.
- That it can guarantee 128k-200k context on 16GB VRAM without tradeoffs.
- That it can safely install Windows GPU drivers, reboot Windows, or flash firmware from inside WSL.
- That uncensored means safe or correct. It means the selected model is less refusal-heavy; factuality and safety still require user judgment.

The project should truthfully claim:

- It is a reproducible installer and verification harness for a strong local uncensored/coding LLM setup on this Windows + WSL + RTX 5080-class machine.
- It gives the user an OpenAI-compatible local API endpoint.
- It gives the user a local CLI wrapper with practical file/shell/PowerShell/Python/web tools.
- It records evidence so future agents can debug from real logs.

## Important historical context for future agents

Earlier work discovered and fixed multiple real issues:

- Normal `nvidia-smi -q -x` XML includes alarming strings such as `<ecc_errors>` even when not a failure, so the normal path now uses concise CSV evidence instead.
- `nvidia-smi --query-gpu=cuda_version` is not supported on this host, so CUDA version evidence comes from the standard `nvidia-smi` banner and `nvcc --version`.
- The interactive Python chat wrapper originally consumed stdin through a heredoc; it now writes the Python program to a temp file and runs it as a file.
- Literal Markdown triple backticks in generated Python caused Bash command substitution during launcher generation; the script now constructs the fence as `chr(96)*3`.
- Windows backslash handling in generated Python path translation needed `chr(92)` to avoid syntax errors.
- PowerShell temp script invocation needed a Windows path such as `C:\Temp\...ps1`, not `/mnt/c/Temp/...ps1`.
- The interface was hardened from chat-only into a tool-capable wrapper after testing showed the old interface could not list folders on `F:`.

## Static validation checklist before committing changes

Future agents should run these from the project root after edits:

```bash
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

These checks do not prove CUDA/model runtime success. Runtime success is proven by the installer’s own verification reports after the user explicitly runs the installer.
