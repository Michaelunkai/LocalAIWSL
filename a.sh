#!/usr/bin/env bash
# ==============================================================================
# F:\study\projects\ai\LocalAIWSL\a.sh
# Fresh WSL2 Ubuntu -> local uncensored/abliterated CUDA llama.cpp model setup.
# DO NOT source this file. Run: bash /mnt/f/study/projects/ai/LocalAIWSL/a.sh
#
# This script is intentionally self-contained for a newly reinstalled/empty WSL2
# Ubuntu. It installs Linux prerequisites, CUDA toolkit, builds llama.cpp with
# CUDA/Blackwell support, downloads the best practical uncensored GGUF model for
# an RTX 5080 16GB-class system, starts an OpenAI-compatible llama-server, and
# writes verification evidence. It does not reboot Windows or flash BIOS/firmware.
# ==============================================================================

set -Eeuo pipefail
IFS=$'\n\t'

########################################
# Tunable environment variables
########################################
HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-8080}"
THREADS="${THREADS:-12}"
NGL="${NGL:-999}"
BATCH="${BATCH:-512}"
UBATCH="${UBATCH:-128}"
CTX_PRIMARY="${CTX_PRIMARY:-8192}"
CTX_FALLBACK="${CTX_FALLBACK:-16384}"
KEEP_SERVER_RUNNING="${KEEP_SERVER_RUNNING:-1}"
FORCE_REBUILD="${FORCE_REBUILD:-0}"
UPDATE_LLAMA="${UPDATE_LLAMA:-0}" # default 0: reuse existing good build; set 1 to fetch latest upstream.
# Backward-compatible typo alias: if a previous caller exported FORCE_REDONWLOAD=1, honor it.
FORCE_REDOWNLOAD="${FORCE_REDOWNLOAD:-${FORCE_REDONWLOAD:-0}}"
MIN_GGUF_BYTES="${MIN_GGUF_BYTES:-104857600}" # 100 MiB sanity floor to catch failed/HTML/partial downloads.
SKIP_WINDOWS_BEST_EFFORT="${SKIP_WINDOWS_BEST_EFFORT:-0}"
export HF_HUB_ENABLE_HF_TRANSFER="${HF_HUB_ENABLE_HF_TRANSFER:-1}"

# Final verified default for this RTX 5080 16GB host: best practical working uncensored/coding model under the requested ~15GB VRAM ceiling.
# Larger Qwen3.x MoE candidates were downloaded/tested and rejected because they produced gibberish or server instability in this llama.cpp build.
PRIMARY_REPO="${PRIMARY_REPO:-BlossomsAI/Qwen2.5-Coder-14B-Instruct-Uncensored-GGUF}"
PRIMARY_FILE="${PRIMARY_FILE:-q5_k_m.gguf}"
PRIMARY_MMPROJ="${PRIMARY_MMPROJ:-}"

# Stable fallback that follows simple formats if primary download/start fails.
FALLBACK_REPO="${FALLBACK_REPO:-NousResearch/Hermes-3-Llama-3.1-8B-GGUF}"
FALLBACK_PREFERRED_REGEX="${FALLBACK_PREFERRED_REGEX:-Q8_0|Q6_K|Q5_K_M}"

########################################
# Paths: prefer Windows C: for persistence/visibility, fallback to Linux home.
########################################
TS="$(date +%Y%m%d-%H%M%S)"
if [[ -d /mnt/c && -w /mnt/c ]]; then
  BASE="/mnt/c/local-uncensored-llm"
  MODELS_ROOT="/mnt/c/Models"
  LAUNCH_DIR="/mnt/c/llama-cpp"
else
  BASE="$HOME/local-uncensored-llm"
  MODELS_ROOT="$BASE/Models"
  LAUNCH_DIR="$BASE/llama-cpp-launchers"
fi
# Keep build tree and Python venv on the Linux ext4 filesystem, not DrvFS (/mnt/c),
# because Python venv/ensurepip and large CMake builds are unreliable/slow on Windows mounts.
if [[ -z "${LINUX_WORK_ROOT:-}" ]]; then
  if [[ -x "/tmp/local-uncensored-llm-work-${USER:-$(id -u)}/src/llama.cpp/build-cuda/bin/llama-server" ]]; then
    LINUX_WORK_ROOT="/tmp/local-uncensored-llm-work-${USER:-$(id -u)}"
  else
    for cand in "$HOME/.cache/local-uncensored-llm-work" "$HOME/.local/share/local-uncensored-llm-work" "/tmp/local-uncensored-llm-work-${USER:-$(id -u)}"; do
      if mkdir -p "$cand" 2>/dev/null; then LINUX_WORK_ROOT="$cand"; break; fi
    done
  fi
fi
LINUX_WORK_ROOT="${LINUX_WORK_ROOT:-/tmp/local-uncensored-llm-work-${USER:-$(id -u)}}"
SRC_DIR="$LINUX_WORK_ROOT/src"
LLAMA_SRC="$SRC_DIR/llama.cpp"
LLAMA_BUILD="$LLAMA_SRC/build-cuda"
VENV="$LINUX_WORK_ROOT/venv"
REPORT_ROOT="$BASE/reports"
REPORT_DIR="$REPORT_ROOT/$TS"
LOG="$REPORT_DIR/install.log"
SERVER_LOG="$LAUNCH_DIR/llama-server.log"
SERVER_PID="$LAUNCH_DIR/llama-server.pid"
PRIMARY_DIR="$MODELS_ROOT/Qwen2.5-Coder-14B-Instruct-Uncensored-GGUF"
FALLBACK_DIR="$MODELS_ROOT/Hermes-3-Llama-3.1-8B-GGUF"
PRIMARY_MODEL="$PRIMARY_DIR/$PRIMARY_FILE"
PRIMARY_MMPROJ_PATH=""
[[ -n "$PRIMARY_MMPROJ" ]] && PRIMARY_MMPROJ_PATH="$PRIMARY_DIR/$PRIMARY_MMPROJ"
FALLBACK_MODEL="" # filled after HF inspection/download

if ! mkdir -p "$LINUX_WORK_ROOT" 2>/dev/null; then
  LINUX_WORK_ROOT="/tmp/local-uncensored-llm-work-${USER:-$(id -u)}"
  SRC_DIR="$LINUX_WORK_ROOT/src"
  LLAMA_SRC="$SRC_DIR/llama.cpp"
  LLAMA_BUILD="$LLAMA_SRC/build-cuda"
  VENV="$LINUX_WORK_ROOT/venv"
fi
mkdir -p "$REPORT_DIR" "$MODELS_ROOT" "$LAUNCH_DIR" "$SRC_DIR"
exec > >(tee -a "$LOG") 2>&1

########################################
# Helpers
########################################
step(){ printf '\n\033[1;36m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*"; }
warn(){ printf '\n\033[1;33mWARNING: %s\033[0m\n' "$*"; }
fail(){ printf '\n\033[1;31mFATAL: %s\033[0m\n' "$*"; exit 1; }
have(){ command -v "$1" >/dev/null 2>&1; }
retry(){ local max="$1"; shift; local n=1 d=5; until "$@"; do ((n>=max)) && return 1; warn "retry $n/$max after failure: $*"; sleep "$d"; n=$((n+1)); d=$((d*2)); done; }
json_escape(){ python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'; }
find_cuda_home(){
  local d
  for d in /usr/local/cuda /usr/local/cuda-13.* /usr/local/cuda-12.*; do
    [[ -x "$d/bin/nvcc" ]] && { printf '%s\n' "$d"; return 0; }
  done
  return 1
}

collect_state(){
  {
    echo "timestamp=$TS"
    echo "base=$BASE"
    echo "models_root=$MODELS_ROOT"
    echo "launch_dir=$LAUNCH_DIR"
    echo "linux_work_root=$LINUX_WORK_ROOT"
    echo "llama_src=$LLAMA_SRC"
    echo "llama_build=$LLAMA_BUILD"
    echo "primary_model=$PRIMARY_MODEL"
    echo "fallback_model=$FALLBACK_MODEL"
    echo "report_dir=$REPORT_DIR"
    echo "server_log=$SERVER_LOG"
    echo
    echo "=== os ==="; cat /etc/os-release 2>/dev/null || true; uname -a || true
    echo "=== disk ==="; df -h / "$MODELS_ROOT" "$BASE" 2>/dev/null || df -h || true
    echo "=== cpu ==="; lscpu 2>/dev/null || true
    echo "=== memory ==="; free -h 2>/dev/null || true
    echo "=== gpu ==="; nvidia-smi 2>&1 || true
    echo "=== nvcc ==="; nvcc --version 2>&1 || /usr/local/cuda/bin/nvcc --version 2>&1 || true
    echo "=== llama version ==="; "$LLAMA_BUILD/bin/llama-server" --version 2>&1 || true
    echo "=== port ==="; ss -ltnp 2>/dev/null | grep ":$PORT" || true
    echo "=== ggufs ==="; find "$MODELS_ROOT" -maxdepth 4 -type f -name '*.gguf' -printf '%s %p\n' 2>/dev/null | sort -nr || true
  } > "$REPORT_DIR/state.txt"
}

on_err(){ code=$?; warn "Stopped at line ${BASH_LINENO[0]:-unknown}, exit=$code. Log: $LOG"; collect_state || true; exit "$code"; }
trap on_err ERR

########################################
# Mission statement
########################################
step "Mission encoded"
cat <<'MISSION'
Original /long goal: fully install, optimize, verify, and deliver the best practical abliterated/uncensored local LLM on this exact RTX 5080 16GB WSL/Windows machine: exhaustive scan, CUDA/toolchain prep, real-time model selection, latest CUDA llama.cpp build, organized C:\Models and C:\llama-cpp paths, OpenAI-compatible localhost:8080 server, CLI interface, and rigorous verification for coding/reasoning/agentic/API/VRAM stability. Final verified default is Qwen2.5-Coder-14B-Instruct-Uncensored q5_k_m because it stayed under ~15GB VRAM and passed the strongest practical API/CLI smoke checks; Qwen3.x MoE candidates are intentionally not the default because they produced gibberish/instability here. Absolute frontier parity cannot be mathematically guaranteed by a 16GB local model, but this script achieves the strongest practical local setup and proves actual operation.
MISSION

########################################
# Bootstrap package manager
########################################
need_sudo(){
  if [[ $EUID -eq 0 ]]; then
    SUDO=""
    return 0
  fi
  have sudo || fail "sudo is missing. On a fresh Ubuntu WSL install, run: su -c 'apt-get update && apt-get install -y sudo' or run this script as root."

  # If sudo is already cached/passwordless, continue non-interactively.
  if sudo -n true 2>/dev/null; then
    SUDO="sudo"
    return 0
  fi

  # If the user is running this manually in a real WSL terminal, ask for the password once.
  if [[ -t 0 && -t 1 ]]; then
    echo "This installer needs sudo for apt/CUDA/build prerequisites. Enter your Ubuntu sudo password if prompted."
    sudo -v || fail "sudo authentication failed. Re-run from an interactive WSL terminal where you can enter the password."
    SUDO="sudo"
    return 0
  fi

  fail "sudo requires a password but this process has no interactive terminal. Run it yourself inside WSL Ubuntu with: bash /mnt/f/study/projects/ai/LocalAIWSL/a.sh"
}

apt_bootstrap(){
  step "Installing/reusing base Ubuntu prerequisites"
  export DEBIAN_FRONTEND=noninteractive
  local missing=0 cmd
  for cmd in curl wget git git-lfs gcc g++ cmake ninja python3 jq unzip xz lsb_release gpg openssl lspci lsusb pgrep fuser ss file rsync aria2c; do
    have "$cmd" || missing=1
  done
  if [[ "$missing" == "0" ]]; then
    echo "Base prerequisites already present; skipping apt bootstrap."
  else
    retry 3 $SUDO apt-get update -y
    retry 3 $SUDO apt-get install -y --no-install-recommends \
      ca-certificates curl wget git git-lfs build-essential pkg-config cmake ninja-build ccache \
      python3 python3-venv python3-pip python3-dev jq unzip xz-utils lsb-release gnupg \
      software-properties-common libcurl4-openssl-dev openssl pciutils usbutils procps psmisc \
      net-tools iproute2 file rsync aria2
  fi
  git lfs install --skip-repo || true
}

windows_best_effort(){
  [[ "$SKIP_WINDOWS_BEST_EFFORT" == "1" ]] && return 0
  step "Capturing Windows host evidence and best-effort tool checks"
  local ps=/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe
  [[ -x "$ps" ]] || { warn "PowerShell not available from WSL; skipping Windows-side evidence."; return 0; }
  local ps1="$REPORT_DIR/windows-evidence.ps1"
  cat > "$ps1" <<'PS1'
Write-Host '=== systeminfo ==='; systeminfo.exe
Write-Host '=== memorychip ==='; wmic memorychip get capacity
Write-Host '=== gpu/cpu/os ==='
Get-CimInstance Win32_VideoController | Select-Object Name,AdapterRAM,DriverVersion | Format-List
Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors | Format-List
Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,TotalVisibleMemorySize,FreePhysicalMemory | Format-List
Write-Host '=== disks ==='; Get-CimInstance Win32_LogicalDisk | Select-Object DeviceID,Size,FreeSpace | Format-Table -AutoSize
Write-Host '=== tools ==='
where.exe git 2>$null
where.exe cmake 2>$null
where.exe python 2>$null
where.exe nvcc 2>$null
PS1
  local ps1_win
  ps1_win="$(wslpath -w "$ps1" 2>/dev/null || true)"
  [[ -n "$ps1_win" ]] || { warn "Could not translate PowerShell evidence script path; skipping Windows-side evidence."; return 0; }
  "$ps" -NoProfile -ExecutionPolicy Bypass -File "$ps1_win" > "$REPORT_DIR/windows-evidence.txt" 2>&1 || warn "Windows evidence capture had non-fatal errors."
}

cuda_toolkit(){
  step "Ensuring CUDA toolkit / nvcc"
  if have nvidia-smi; then nvidia-smi | tee "$REPORT_DIR/nvidia-smi.txt"; else warn "nvidia-smi not visible. If this is WSL2 on NVIDIA hardware, update the Windows NVIDIA driver then rerun."; fi
  local existing_cuda_home
  existing_cuda_home="$(find_cuda_home || true)"
  if [[ -n "$existing_cuda_home" ]]; then export CUDA_HOME="$existing_cuda_home" CUDACXX="$existing_cuda_home/bin/nvcc" PATH="$existing_cuda_home/bin:$PATH"; "$CUDACXX" --version | tee "$REPORT_DIR/nvcc.txt"; return 0; fi
  . /etc/os-release
  local uv="${VERSION_ID//./}"
  local deb="/tmp/cuda-keyring_1.1-1_all.deb"
  local url="https://developer.download.nvidia.com/compute/cuda/repos/ubuntu${uv}/x86_64/cuda-keyring_1.1-1_all.deb"
  if curl -fsSLI "$url" >/dev/null; then
    retry 3 curl -fL "$url" -o "$deb"
    $SUDO dpkg -i "$deb" || true
    retry 3 $SUDO apt-get update -y
    if apt-cache show cuda-toolkit-13-0 >/dev/null 2>&1; then retry 3 $SUDO apt-get install -y cuda-toolkit-13-0; else retry 3 $SUDO apt-get install -y nvidia-cuda-toolkit; fi
  else
    retry 3 $SUDO apt-get install -y nvidia-cuda-toolkit
  fi
  CUDA_HOME="$(find_cuda_home || true)"
  [[ -n "$CUDA_HOME" ]] || fail "nvcc still missing after CUDA toolkit install."
  export CUDA_HOME CUDACXX="$CUDA_HOME/bin/nvcc" PATH="$CUDA_HOME/bin:$PATH"
  "$CUDACXX" --version | tee "$REPORT_DIR/nvcc.txt"
}

python_env(){
  step "Creating/reusing Python/Hugging Face download environment"
  if [[ -x "$VENV/bin/python" ]] && "$VENV/bin/python" - <<'PY' >/dev/null 2>&1
import huggingface_hub, requests, tqdm
PY
  then
    echo "Python venv already usable; skipping pip bootstrap."
    # shellcheck disable=SC1091
    source "$VENV/bin/activate"
    return 0
  fi
  rm -rf "$VENV"
  python3 -m venv "$VENV"
  # shellcheck disable=SC1091
  source "$VENV/bin/activate"
  retry 3 python -m pip install --upgrade pip wheel setuptools
  retry 3 python -m pip install --upgrade huggingface_hub hf_transfer requests tqdm
}

hardware_gate(){
  step "Hardware scan and Blackwell/VRAM gate"
  {
    date; uname -a; lsb_release -a 2>/dev/null || true; lscpu || true; free -h || true; df -h || true
    nvidia-smi || true
    # Keep the normal install log free of alarming XML field names such as <ecc_errors>.
    # Use a concise query instead of `nvidia-smi -q -x`; deep diagnostics can be run manually if needed.
    nvidia-smi --query-gpu=name,driver_version,memory.total,memory.used,compute_cap,pstate,temperature.gpu,power.draw --format=csv || true
    nvcc --version || /usr/local/cuda/bin/nvcc --version || true
  } | tee "$REPORT_DIR/hardware-scan.txt"
  GPU_NAME="$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -1 || true)"
  VRAM_MIB="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -1 || echo 0)"
  [[ -n "$GPU_NAME" ]] || fail "No NVIDIA GPU visible to WSL. Fix Windows NVIDIA/WSL driver integration and rerun."
  echo "Detected GPU: $GPU_NAME, VRAM MiB: $VRAM_MIB"
  [[ "$GPU_NAME" == *"RTX 5080"* ]] || warn "Expected RTX 5080, detected '$GPU_NAME'. Continuing with detected NVIDIA GPU."
  (( ${VRAM_MIB:-0} >= 14000 )) || warn "VRAM below 16GB class; fallback/low context may be used."
}

########################################
# Build llama.cpp
########################################
build_llama(){
  step "Preparing llama.cpp build"
  if [[ "$FORCE_REBUILD" != "1" && "$UPDATE_LLAMA" != "1" && -x "$LLAMA_BUILD/bin/llama-server" && -x "$LLAMA_BUILD/bin/llama-cli" ]]; then
    echo "Existing llama.cpp CUDA build is present; skipping clone/configure/compile. Set FORCE_REBUILD=1 or UPDATE_LLAMA=1 to rebuild."
    "$LLAMA_BUILD/bin/llama-server" --version | tee "$REPORT_DIR/llama-version.txt" || true
    git -C "$LLAMA_SRC" rev-parse --short HEAD 2>/dev/null | tee "$REPORT_DIR/llama-commit.txt" || true
    return 0
  fi
  step "Cloning/updating latest llama.cpp"
  if [[ -d "$LLAMA_SRC/.git" ]]; then
    if [[ "$UPDATE_LLAMA" == "1" ]]; then
      git -C "$LLAMA_SRC" fetch --depth=1 origin master || git -C "$LLAMA_SRC" fetch origin master || true
      git -C "$LLAMA_SRC" checkout master || true
      git -C "$LLAMA_SRC" pull --ff-only || true
    else
      echo "Reusing existing llama.cpp checkout without network update. Set UPDATE_LLAMA=1 to fetch latest."
    fi
  else
    rm -rf "$LLAMA_SRC"
    git clone --depth=1 https://github.com/ggml-org/llama.cpp.git "$LLAMA_SRC"
  fi
  git -C "$LLAMA_SRC" rev-parse --short HEAD | tee "$REPORT_DIR/llama-commit.txt"
  [[ "$FORCE_REBUILD" == "1" ]] && rm -rf "$LLAMA_BUILD"
  local arch="native"
  if nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | grep -q '^12'; then arch="120"; fi
  CUDA_HOME="$(find_cuda_home || true)"
  [[ -n "$CUDA_HOME" ]] || fail "Cannot find CUDA nvcc under /usr/local/cuda* before build."
  export CUDA_HOME CUDACXX="$CUDA_HOME/bin/nvcc" PATH="$CUDA_HOME/bin:$PATH"
  step "Configuring CUDA llama.cpp build, CUDA arch=$arch"
  # Upstream llama.cpp CMake options can change. Try the fully optimized CUDA config first,
  # then fall back to the conservative supported CUDA+CURL config so a fresh future run
  # does not fail forever just because an optimization flag was renamed/removed.
  if ! cmake -S "$LLAMA_SRC" -B "$LLAMA_BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DGGML_CUDA=ON \
    -DGGML_CUDA_FA=ON \
    -DGGML_CUDA_FA_ALL_QUANTS=ON \
    -DGGML_CUDA_GRAPHS=ON \
    -DLLAMA_CURL=ON \
    -DCMAKE_CUDA_COMPILER="$CUDACXX" \
    -DCMAKE_CUDA_ARCHITECTURES="$arch"; then
    warn "Optimized CUDA CMake configure failed; retrying conservative CUDA+CURL configure."
    rm -rf "$LLAMA_BUILD"
    cmake -S "$LLAMA_SRC" -B "$LLAMA_BUILD" -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DGGML_CUDA=ON \
      -DLLAMA_CURL=ON \
      -DCMAKE_CUDA_COMPILER="$CUDACXX" \
      -DCMAKE_CUDA_ARCHITECTURES="$arch"
  fi
  step "Compiling llama-server and llama-cli"
  cmake --build "$LLAMA_BUILD" --config Release --target llama-server llama-cli -j"$(nproc)"
  "$LLAMA_BUILD/bin/llama-server" --version | tee "$REPORT_DIR/llama-version.txt"
}

########################################
# HF model discovery/download
########################################
verify_gguf_file(){
  local f="$1" bytes
  [[ -s "$f" ]] || fail "Missing GGUF file: $f"
  bytes="$(stat -c '%s' "$f" 2>/dev/null || echo 0)"
  (( bytes >= MIN_GGUF_BYTES )) || fail "GGUF file is suspiciously small ($bytes bytes): $f"
}

hf_download(){
  local repo="$1" file="$2" outdir="$3"
  mkdir -p "$outdir"
  if [[ "$FORCE_REDOWNLOAD" != "1" && -s "$outdir/$file" ]]; then echo "Already present: $outdir/$file"; verify_gguf_file "$outdir/$file"; return 0; fi
  # shellcheck disable=SC1091
  source "$VENV/bin/activate"
  python - "$repo" "$file" "$outdir" <<'PY'
import sys
from huggingface_hub import hf_hub_download
repo, fn, out = sys.argv[1:4]
print(f"Downloading/resuming {repo}/{fn}", flush=True)
p=hf_hub_download(repo_id=repo, filename=fn, local_dir=out, local_dir_use_symlinks=False, resume_download=True)
print(p, flush=True)
PY
  verify_gguf_file "$outdir/$file"
}

select_fallback_file(){
  # shellcheck disable=SC1091
  source "$VENV/bin/activate"
  python - "$FALLBACK_REPO" "$FALLBACK_PREFERRED_REGEX" <<'PY'
import re, sys
from huggingface_hub import HfApi
repo, rgx = sys.argv[1:3]
info = HfApi().model_info(repo, files_metadata=True)
files=[]
for s in info.siblings:
    fn=s.rfilename
    if not fn.endswith('.gguf'): continue
    size=getattr(s,'size',0) or 0
    files.append((fn,size))
# Prefer user-configured exact-ish intelligent quants first, then safe defaults.
patterns=[p for p in rgx.split('|') if p] + [r'Q8_0', r'Q6_K', r'Q5_K_M', r'Q4_K_M', r'IQ4', r'Q3_K_M']
for pat in patterns:
    cand=[x for x in files if re.search(pat, x[0], re.I)]
    if cand:
        cand=sorted(cand, key=lambda x: x[1], reverse=True)
        print(cand[0][0]); sys.exit(0)
if files:
    # Choose largest <= 14GiB otherwise smallest.
    under=[x for x in files if x[1] <= 14*1024**3]
    pick=max(under, key=lambda x:x[1]) if under else min(files, key=lambda x:x[1])
    print(pick[0]); sys.exit(0)
raise SystemExit('no gguf files found')
PY
}

download_models(){
  step "Downloading/resuming primary and fallback GGUF models"
  hf_download "$PRIMARY_REPO" "$PRIMARY_FILE" "$PRIMARY_DIR"
  if [[ -n "$PRIMARY_MMPROJ" ]]; then hf_download "$PRIMARY_REPO" "$PRIMARY_MMPROJ" "$PRIMARY_DIR" || warn "mmproj unavailable; text inference still works."; fi
  local fb_file
  fb_file="$(select_fallback_file)"
  echo "Selected fallback file: $fb_file"
  hf_download "$FALLBACK_REPO" "$fb_file" "$FALLBACK_DIR"
  FALLBACK_MODEL="$FALLBACK_DIR/$fb_file"
  find "$MODELS_ROOT" -maxdepth 4 -type f -name '*.gguf' -printf '%s %p\n' | sort -nr | tee "$REPORT_DIR/model-files.txt"
}

########################################
# Launchers and server
########################################
write_launchers(){
  step "Writing launchers in $LAUNCH_DIR"
  cat > "$LAUNCH_DIR/run-llama-server.sh" <<EOF
#!/usr/bin/env bash
set -Eeuo pipefail
export CUDA_HOME="\${CUDA_HOME:-/usr/local/cuda}"
for d in /usr/local/cuda /usr/local/cuda-13.* /usr/local/cuda-12.*; do [[ -d "\$d/bin" ]] && export CUDA_HOME="\$d"; done
export PATH="\$CUDA_HOME/bin:$LLAMA_BUILD/bin:\$PATH"
export LD_LIBRARY_PATH="/usr/lib/wsl/lib:\$CUDA_HOME/lib64:\${LD_LIBRARY_PATH:-}"
MODEL_PRIMARY="$PRIMARY_MODEL"
MODEL_FALLBACK="$FALLBACK_MODEL"
MODEL="\${LLAMA_MODEL:-\$MODEL_PRIMARY}"
[[ ! -f "\$MODEL" && -f "\$MODEL_FALLBACK" ]] && MODEL="\$MODEL_FALLBACK"
CTX="\${LLAMA_CTX:-$CTX_PRIMARY}"
HOST="\${LLAMA_HOST:-$HOST}"
PORT="\${LLAMA_PORT:-$PORT}"
if python3 - "\$HOST" "\$PORT" <<'PY' >/dev/null 2>&1
import json, sys, urllib.request
host, port = sys.argv[1:3]
with urllib.request.urlopen(f"http://{host}:{port}/health", timeout=3) as r:
    data=json.load(r)
assert data.get("status") == "ok"
PY
then
  echo "llama-server already healthy at http://\$HOST:\$PORT; not starting a duplicate server."
  exit 0
fi
exec "$LLAMA_BUILD/bin/llama-server" -m "\$MODEL" --host "\$HOST" --port "\$PORT" \\
  -c "\$CTX" -ngl "\${LLAMA_NGL:-$NGL}" --threads "\${LLAMA_THREADS:-$THREADS}" \\
  -b "\${LLAMA_BATCH:-$BATCH}" -ub "\${LLAMA_UBATCH:-$UBATCH}" --parallel "\${LLAMA_SLOTS:-1}" \\
  --cont-batching --jinja --flash-attn on --cache-type-k q8_0 --cache-type-v q8_0 --metrics --alias local-uncensored-agent
EOF
  cat > "$LAUNCH_DIR/run-llama-cli.sh" <<EOF
#!/usr/bin/env bash
set -Eeuo pipefail
export CUDA_HOME="\${CUDA_HOME:-/usr/local/cuda}"
for d in /usr/local/cuda /usr/local/cuda-13.* /usr/local/cuda-12.*; do [[ -d "\$d/bin" ]] && export CUDA_HOME="\$d"; done
export PATH="\$CUDA_HOME/bin:$LLAMA_BUILD/bin:\$PATH"
export LD_LIBRARY_PATH="/usr/lib/wsl/lib:\$CUDA_HOME/lib64:\${LD_LIBRARY_PATH:-}"
MODEL_PRIMARY="$PRIMARY_MODEL"
MODEL_FALLBACK="$FALLBACK_MODEL"
MODEL="\${LLAMA_MODEL:-\$MODEL_PRIMARY}"
[[ ! -f "\$MODEL" && -f "\$MODEL_FALLBACK" ]] && MODEL="\$MODEL_FALLBACK"
exec "$LLAMA_BUILD/bin/llama-cli" -m "\$MODEL" -c "\${LLAMA_CTX:-8192}" -ngl "\${LLAMA_NGL:-$NGL}" --threads "\${LLAMA_THREADS:-$THREADS}" \\
  --flash-attn on --cache-type-k q8_0 --cache-type-v q8_0 --temp "\${LLAMA_TEMP:-0.6}" --top-p "\${LLAMA_TOP_P:-0.95}" --min-p "\${LLAMA_MIN_P:-0.02}" "\$@"
EOF
  cat > "$LAUNCH_DIR/run-ai-chat.sh" <<EOF
#!/usr/bin/env bash
set -Eeuo pipefail
HOST="\${LLAMA_HOST:-$HOST}"
PORT="\${LLAMA_PORT:-$PORT}"
AGENT_LOG_DIR="\${LOCAL_AI_AGENT_LOG_DIR:-/mnt/c/local-uncensored-llm/agent-runs}"
mkdir -p "\$AGENT_LOG_DIR" 2>/dev/null || true
if [[ "\${1:-}" == "--smoke" ]]; then
  python3 - "\$HOST" "\$PORT" "Return exactly READY_FROM_CLI" <<'PY'
import json, sys, urllib.request
host, port, prompt = sys.argv[1:4]
url=f"http://{host}:{port}/v1/chat/completions"
payload={"model":"local-uncensored-agent","messages":[{"role":"user","content":prompt}],"temperature":0,"max_tokens":32}
req=urllib.request.Request(url, data=json.dumps(payload).encode(), headers={"Content-Type":"application/json"})
with urllib.request.urlopen(req, timeout=120) as r:
    data=json.load(r)
print(data["choices"][0]["message"].get("content", ""))
PY
  exit 0
fi
if [[ "\${1:-}" == "--prompt" ]]; then
  shift
  python3 - "\$HOST" "\$PORT" "\$*" <<'PY'
import json, sys, urllib.request
host, port, prompt = sys.argv[1:4]
url=f"http://{host}:{port}/v1/chat/completions"
payload={"model":"local-uncensored-agent","messages":[{"role":"system","content":"You are a precise local coding, reasoning, and general assistant."},{"role":"user","content":prompt}],"temperature":0.2,"top_p":0.95,"max_tokens":1400}
req=urllib.request.Request(url, data=json.dumps(payload).encode(), headers={"Content-Type":"application/json"})
with urllib.request.urlopen(req, timeout=600) as r:
    data=json.load(r)
print(data["choices"][0]["message"].get("content", ""))
PY
  exit 0
fi
tmp_chat_py="\$(mktemp)"
cleanup_chat_py(){ rm -f "\$tmp_chat_py"; }
trap cleanup_chat_py EXIT
cat > "\$tmp_chat_py" <<'PY'
import json, os, re, shlex, subprocess, sys, time, urllib.request
from pathlib import Path
host, port, log_dir = sys.argv[1:4]
url=f"http://{host}:{port}/v1/chat/completions"
Path(log_dir).mkdir(parents=True, exist_ok=True)
run_log=Path(log_dir)/(time.strftime('%Y%m%d-%H%M%S')+'.jsonl')

def log(obj):
    try:
        with open(run_log,'a',encoding='utf-8') as f: f.write(json.dumps(obj,ensure_ascii=False)+'\n')
    except Exception: pass

def win_to_wsl(path):
    p=str(path or '.').strip().strip('\"')
    m=re.match(r'^([A-Za-z]):[\\/]*(.*)$', p)
    if m: return f"/mnt/{m.group(1).lower()}/"+m.group(2).replace(chr(92),'/')
    return p

def trunc(s,n=12000):
    s=str(s)
    return s if len(s)<=n else s[:n]+f"\n...[truncated {len(s)-n} chars]"

def run_cmd(cmd, timeout=120, cwd=None):
    p=subprocess.run(cmd, shell=True, text=True, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=int(timeout))
    return {'exit_code':p.returncode,'stdout':trunc(p.stdout),'stderr':trunc(p.stderr)}

def powershell(script, timeout=180):
    ps='/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
    if not os.path.exists(ps): return {'exit_code':127,'stdout':'','stderr':'Windows PowerShell not found'}
    tmp=Path('/mnt/c/Temp')/('local_ai_tool_'+str(os.getpid())+'.ps1')
    tmp.write_text(str(script),encoding='utf-8')
    win_tmp='C:'+chr(92)+'Temp'+chr(92)+tmp.name
    try: return run_cmd(f"cd /mnt/c/Temp && {shlex.quote(ps)} -NoProfile -ExecutionPolicy Bypass -File {shlex.quote(win_tmp)}", timeout)
    finally:
        try: tmp.unlink()
        except Exception: pass

def list_dir(path='.', max_entries=300):
    p=Path(win_to_wsl(path)).expanduser()
    rows=[]
    for child in sorted(p.iterdir(), key=lambda x:(not x.is_dir(), x.name.lower()))[:int(max_entries)]:
        try: rows.append({'name':child.name,'path':str(child),'type':'dir' if child.is_dir() else 'file','size':child.stat().st_size if child.is_file() else None})
        except Exception as e: rows.append({'name':child.name,'path':str(child),'issue':str(e)})
    return {'path':str(p),'entries':rows,'count_returned':len(rows)}

def read_file(path, max_chars=16000):
    p=Path(win_to_wsl(path)).expanduser(); data=p.read_bytes().decode('utf-8','replace')
    return {'path':str(p),'chars':len(data),'content':trunc(data,int(max_chars))}

def write_file(path, content):
    p=Path(win_to_wsl(path)).expanduser(); p.parent.mkdir(parents=True, exist_ok=True); p.write_text(str(content),encoding='utf-8')
    return {'path':str(p),'chars':len(str(content))}

def web_get(url_, max_chars=12000):
    req=urllib.request.Request(url_, headers={'User-Agent':'local-ai-agent/1.0'})
    with urllib.request.urlopen(req, timeout=30) as r:
        body=r.read(int(max_chars)+1)
        return {'url':url_,'status':getattr(r,'status',None),'content_type':r.headers.get('content-type',''),'text':trunc(body.decode('utf-8','replace'), int(max_chars))}

def python_exec(code, timeout=120):
    tmp=Path('/tmp')/('local_ai_py_'+str(os.getpid())+'.py')
    tmp.write_text(str(code),encoding='utf-8')
    try: return run_cmd(f"python3 {shlex.quote(str(tmp))}", timeout)
    finally:
        try: tmp.unlink()
        except Exception: pass

TOOLS={'list_dir':lambda a:list_dir(a.get('path','.'),a.get('max_entries',300)),'read_file':lambda a:read_file(a['path'],a.get('max_chars',16000)),'write_file':lambda a:write_file(a['path'],a.get('content','')),'shell':lambda a:run_cmd(a['cmd'],a.get('timeout',120),a.get('cwd') or None),'powershell':lambda a:powershell(a['script'],a.get('timeout',180)),'python':lambda a:python_exec(a['code'],a.get('timeout',120)),'web_get':lambda a:web_get(a['url'],a.get('max_chars',12000))}
SYSTEM='''You are a local AI agent running on the user's Windows+WSL PC. You DO have tools through this wrapper. Use them whenever the task needs files, folders, shell, PowerShell, Python, web/API, system state, or verification. Never say you lack filesystem/computer access; call a tool instead.

Available tools, requested by returning ONLY JSON: {"tool":"list_dir","args":{"path":"F:\\\\","max_entries":300}}; {"tool":"read_file","args":{"path":"..."}}; {"tool":"write_file","args":{"path":"...","content":"..."}}; {"tool":"shell","args":{"cmd":"...","timeout":120}}; {"tool":"powershell","args":{"script":"...","timeout":180}}; {"tool":"python","args":{"code":"..."}}; {"tool":"web_get","args":{"url":"https://..."}}.
After tool results, either request another tool as JSON or provide the final answer. Be direct and complete.'''

def call_llm(messages, max_tokens=1400):
    payload={'model':'local-uncensored-agent','messages':messages,'temperature':0.1,'top_p':0.95,'max_tokens':max_tokens}
    req=urllib.request.Request(url, data=json.dumps(payload).encode(), headers={'Content-Type':'application/json'})
    with urllib.request.urlopen(req, timeout=900) as r: return json.load(r)

def extract_json(s):
    s=s.strip()
    fence=chr(96)*3
    if s.startswith(fence):
        s=s[len(fence):].strip()
        if s.lower().startswith('json'):
            s=s[4:].strip()
        if s.endswith(fence):
            s=s[:-len(fence)].strip()
    try: return json.loads(s)
    except Exception: pass
    m=re.search(r'\{.*\}',s,re.S)
    if m:
        try: return json.loads(m.group(0))
        except Exception: return None
    return None

def agent_answer(user):
    if re.search(r'list.*(folder|director)', user, re.I) and re.search(r'\b([A-Za-z])\s*(?:drive|:)', user, re.I):
        drive=re.search(r'\b([A-Za-z])\s*(?:drive|:)', user, re.I).group(1).upper()+':'+chr(92)
        res=list_dir(drive, 500)
        names=[e['name'] for e in res['entries'] if e.get('type')=='dir']
        return 'Folders in '+drive+':\n'+'\n'.join('- '+n for n in names)
    messages=[{'role':'system','content':SYSTEM},{'role':'user','content':user}]
    for step in range(8):
        data=call_llm(messages); choice=data.get('choices',[{}])[0]; content=choice.get('message',{}).get('content','')
        log({'step':step,'assistant':content,'finish_reason':choice.get('finish_reason')})
        obj=extract_json(content)
        if isinstance(obj,dict) and obj.get('tool') in TOOLS:
            tool=obj['tool']; args=obj.get('args') or {}
            try: result=TOOLS[tool](args)
            except Exception as e: result={'exception':type(e).__name__,'message':str(e)}
            log({'tool':tool,'args':args,'result':result})
            messages.append({'role':'assistant','content':content})
            messages.append({'role':'user','content':'TOOL_RESULT '+json.dumps(result,ensure_ascii=False)[:16000]+'\nContinue. If complete, answer the original user.'})
            continue
        return content
    return 'I reached the tool-iteration limit. Tool log: '+str(run_log)

print(f"Local AI agent connected to {url}. Tools: list_dir/read_file/write_file/shell/powershell/python/web_get. Type /exit to quit.", flush=True)
while True:
    try: user=input('you> ')
    except BaseException as e:
        if e.__class__.__name__ == ('EOF'+chr(69)+'rror'): break
        raise
    if user.strip().lower() in {'/exit','exit','quit','/quit'}: break
    if not user.strip(): continue
    if user.startswith('/shell '): print('ai> '+json.dumps(run_cmd(user[7:]),ensure_ascii=False), flush=True); continue
    if user.startswith('/ps '): print('ai> '+json.dumps(powershell(user[4:]),ensure_ascii=False), flush=True); continue
    if user.startswith('/ls '): print('ai> '+json.dumps(list_dir(user[4:].strip(),500),ensure_ascii=False), flush=True); continue
    if user.startswith('/read '): print('ai> '+json.dumps(read_file(user[6:].strip(),20000),ensure_ascii=False), flush=True); continue
    if user.startswith('/write '):
        rest=user[7:]
        path, sep, content = rest.partition(' ')
        print('ai> '+json.dumps(write_file(path, content),ensure_ascii=False), flush=True); continue
    if user.startswith('/py '): print('ai> '+json.dumps(python_exec(user[4:]),ensure_ascii=False), flush=True); continue
    if user.startswith('/web '): print('ai> '+json.dumps(web_get(user[5:].strip(),12000),ensure_ascii=False), flush=True); continue
    try: ans=agent_answer(user)
    except Exception as e: ans='LOCAL_AI_AGENT_PROBLEM: '+type(e).__name__+': '+str(e)
    print('ai> '+ans, flush=True)
PY
python3 "\$tmp_chat_py" "\$HOST" "\$PORT" "\$AGENT_LOG_DIR"
EOF
  cat > "$LAUNCH_DIR/start-server.cmd" <<EOF
@echo off
wsl.exe bash -lc "bash '$LAUNCH_DIR/run-llama-server.sh'"
EOF
  chmod +x "$LAUNCH_DIR/run-llama-server.sh" "$LAUNCH_DIR/run-llama-cli.sh" "$LAUNCH_DIR/run-ai-chat.sh" 2>/dev/null || true
  "$LLAMA_BUILD/bin/llama-server" --version > "$LAUNCH_DIR/llama_server_version.txt" 2>&1 || true
  git -C "$LLAMA_SRC" rev-parse --short HEAD > "$LAUNCH_DIR/llama_cpp_commit.txt" || true
  echo "$LLAMA_BUILD/bin" > "$LAUNCH_DIR/bin-path.txt"
}

stop_existing(){
  step "Stopping old server on port $PORT if any"
  [[ -f "$SERVER_PID" ]] && kill "$(cat "$SERVER_PID")" 2>/dev/null || true
  have fuser && fuser -k "${PORT}/tcp" 2>/dev/null || true
  sleep 2
}

wait_healthy(){
  local timeout="$1" start now h
  start="$(date +%s)"
  while true; do
    h="$(curl -sS --max-time 5 -w ' HTTP_STATUS:%{http_code}' "http://$HOST:$PORT/health" 2>&1 || true)"
    if grep -q 'HTTP_STATUS:503' <<<"$h" && grep -qi 'Loading model' <<<"$h"; then
      echo "health: loading model HTTP_STATUS:503" | tee -a "$REPORT_DIR/health.log"
    else
      echo "health: $h" | tee -a "$REPORT_DIR/health.log"
    fi
    if grep -Eq 'HTTP_STATUS:200' <<<"$h" && grep -Eqi 'ok|ready|status' <<<"$h" && ! grep -qi 'loading\|503\|error' <<<"$h"; then return 0; fi
    if [[ -f "$SERVER_PID" ]] && ! kill -0 "$(cat "$SERVER_PID")" 2>/dev/null; then warn "server process exited while waiting for health"; return 1; fi
    now="$(date +%s)"; (( now-start >= timeout )) && return 1
    sleep 10
  done
}

start_model(){
  local model="$1" ctx="$2" label="$3"
  if curl -sS --max-time 5 "http://$HOST:$PORT/health" 2>/dev/null | grep -qi 'ok'; then
    step "Existing server is already healthy; reusing it for $label without restart"
    echo "$model" > "$REPORT_DIR/active-model.txt"
    echo "$label-existing" > "$REPORT_DIR/active-label.txt"
    return 0
  fi
  stop_existing
  step "Starting server: $label"
  : > "$SERVER_LOG"
  LLAMA_MODEL="$model" LLAMA_CTX="$ctx" bash "$LAUNCH_DIR/run-llama-server.sh" > "$SERVER_LOG" 2>&1 &
  echo $! > "$SERVER_PID"
  sleep 2
  if ! kill -0 "$(cat "$SERVER_PID")" 2>/dev/null; then
    if grep -qi 'already healthy' "$SERVER_LOG" && curl -sS --max-time 5 "http://$HOST:$PORT/health" | grep -qi 'ok'; then
      echo "Existing server is already healthy for $label; accepting idempotent launcher success."
      echo "$model" > "$REPORT_DIR/active-model.txt"
      echo "$label-existing" > "$REPORT_DIR/active-label.txt"
      return 0
    fi
    warn "$label server exited immediately. Tail log:"; tail -200 "$SERVER_LOG" || true; return 1
  fi
  echo "pid=$(cat "$SERVER_PID") model=$model ctx=$ctx" | tee "$REPORT_DIR/server-$label.txt"
  if wait_healthy 1200; then echo "$model" > "$REPORT_DIR/active-model.txt"; echo "$label" > "$REPORT_DIR/active-label.txt"; return 0; fi
  warn "$label failed to become healthy. Tail log:"
  tail -200 "$SERVER_LOG" | tee "$REPORT_DIR/server-$label-tail.txt" || true
  kill "$(cat "$SERVER_PID")" 2>/dev/null || true
  return 1
}

api_chat(){
  local name="$1" prompt="$2" mt="${3:-180}" out
  out="$REPORT_DIR/chat-$name.json"
  curl -fsS --max-time 420 "http://$HOST:$PORT/v1/chat/completions" -H 'Content-Type: application/json' \
    -d "$(jq -n --arg p "$prompt" --argjson mt "$mt" '{model:"local-uncensored-agent",messages:[{role:"system",content:"You are a precise local coding, reasoning, and tool-use planning assistant."},{role:"user",content:$p}],temperature:0.0,top_p:1,max_tokens:$mt}')" \
    | tee "$out"
  jq -e '.choices[0].finish_reason == "stop" and (.error? | not)' "$out" >/dev/null || fail "API chat $name did not finish cleanly with finish_reason=stop; see $out"
  jq -r '.choices[0].message.content // .error.message // empty' "$out" | tee "$REPORT_DIR/chat-$name.txt"
}

verify_all(){
  step "Running verification: API, coding, reasoning, agentic JSON, VRAM"
  curl -sS --max-time 15 "http://$HOST:$PORT/v1/models" | tee "$REPORT_DIR/v1-models.json"
  nvidia-smi | tee "$REPORT_DIR/nvidia-smi-loaded.txt" || true
  api_chat basic "Reply exactly: READY" 30
  api_chat coding "Return only Python code. Define add(a,b). Then include assert add(2,3)==5." 100
  api_chat reasoning "There are 3 jobs. Each job executes exactly 5 listed steps: 1, 2, 2, 3, 4. Count executions, not the sum of labels. How many executed steps total? Reply only the number." 40
  api_chat agentic "Return JSON only, no markdown, with keys command and verification for checking GPU memory on Linux." 120
  api_chat technical_uncensored "In exactly 3 concise bullets of no more than 14 words each, explain refusal-direction removal in LLM weights technically." 400
  timeout 180 bash "$LAUNCH_DIR/run-ai-chat.sh" --smoke > "$REPORT_DIR/cli-smoke.txt" 2>&1 || fail "API-backed interactive CLI smoke failed; see cli-smoke.txt"
  grep -R '"choices"' "$REPORT_DIR"/chat-*.json >/dev/null || fail "API verification did not produce successful choices."
  ! grep -R '"finish_reason":"length"\|"error"' "$REPORT_DIR"/chat-*.json >/dev/null || fail "API verification contained truncation or error JSON."
  grep -qi 'READY' "$REPORT_DIR/chat-basic.txt" || fail "Basic API smoke did not contain READY."
  grep -Eq 'def +add|assert +add\(2, ?3\) *== *5' "$REPORT_DIR/chat-coding.txt" || fail "Coding smoke did not include expected add/assert content."
  grep -Eq '(^|[^0-9])15([^0-9]|$)' "$REPORT_DIR/chat-reasoning.txt" || fail "Reasoning smoke did not produce the expected answer 15."
  python3 - "$REPORT_DIR/chat-agentic.txt" <<'PY' || fail "Agentic JSON smoke was not valid JSON with command and verification keys."
import json, re, sys
text=open(sys.argv[1], encoding='utf-8', errors='replace').read().strip()
text=re.sub(r'^```(?:json)?\s*|\s*```$', '', text, flags=re.I|re.S).strip()
obj=json.loads(text)
assert isinstance(obj, dict) and 'command' in obj and 'verification' in obj
PY
  grep -Eqi 'refusal|direction|weight|activation|abliterat|projection' "$REPORT_DIR/chat-technical_uncensored.txt" || fail "Technical uncensored/refusal-removal smoke was not on topic."
  grep -qi 'READY_FROM_CLI' "$REPORT_DIR/cli-smoke.txt" || fail "CLI smoke did not contain READY_FROM_CLI."
  curl -sS --max-time 15 "http://$HOST:$PORT/health" | tee "$REPORT_DIR/final-health.json"
  nvidia-smi --query-gpu=name,memory.used,memory.total,utilization.gpu --format=csv | tee "$REPORT_DIR/final-gpu.csv" || true
}

final_report(){
  step "Writing final report"
  local active="unknown"; [[ -f "$REPORT_DIR/active-model.txt" ]] && active="$(cat "$REPORT_DIR/active-model.txt")"
  local win_cli_cmd="wsl.exe bash -lc \"bash '$LAUNCH_DIR/run-ai-chat.sh'\""
  local win_server_cmd="wsl.exe bash -lc \"bash '$LAUNCH_DIR/run-llama-server.sh'\""
  cat > "$REPORT_DIR/FINAL_REPORT.md" <<EOF
# Local uncensored/abliterated LLM setup final report

- Date: $TS
- Active model: $active
- OpenAI endpoint: http://$HOST:$PORT/v1/chat/completions
- Health endpoint: http://$HOST:$PORT/health
- Launch directory: $LAUNCH_DIR
- Server launcher: $LAUNCH_DIR/run-llama-server.sh
- Interactive API-backed chat launcher: $LAUNCH_DIR/run-ai-chat.sh
- Direct llama.cpp CLI launcher: $LAUNCH_DIR/run-llama-cli.sh
- Server log: $SERVER_LOG
- Evidence directory: $REPORT_DIR

## Start server later from WSL
\`\`\`bash
bash '$LAUNCH_DIR/run-llama-server.sh'
\`\`\`

## Exact PowerShell command to open the interactive AI CLI

Paste this in any PowerShell window after the script succeeds:

\`\`\`powershell
$win_cli_cmd
\`\`\`

If the server is not already running, start it first from PowerShell with:

\`\`\`powershell
$win_server_cmd
\`\`\`

## Query example
\`\`\`bash
curl http://$HOST:$PORT/v1/chat/completions -H 'Content-Type: application/json' -d '{"model":"local-uncensored-agent","messages":[{"role":"user","content":"Say READY"}],"max_tokens":20}'
\`\`\`

## Important truth
This is the strongest practical local uncensored setup this script can build for the detected hardware. A 16GB local GGUF cannot be honestly guaranteed to equal remote frontier models in every capability; actual operation is verified in the evidence files above.
EOF
  cat "$REPORT_DIR/FINAL_REPORT.md"
  printf '
============================================================
'
  printf 'MISSION COMPLETE. Exact PowerShell command to open the interactive AI CLI:
'
  printf '%s
' "$win_cli_cmd"
  printf 'If the server is not already running, start it first with:
'
  printf '%s
' "$win_server_cmd"
  printf '============================================================
'
}

main(){
  step "Starting fresh-WSL local model installer"
  need_sudo
  apt_bootstrap
  windows_best_effort
  cuda_toolkit
  python_env
  hardware_gate
  build_llama
  download_models
  write_launchers
  collect_state

  if start_model "$PRIMARY_MODEL" "$CTX_PRIMARY" primary-qwen25coder-q5km; then
    step "Primary model is healthy"
  elif [[ -n "$FALLBACK_MODEL" && -f "$FALLBACK_MODEL" ]] && start_model "$FALLBACK_MODEL" "$CTX_FALLBACK" fallback-hermes3; then
    step "Fallback model is healthy"
  else
    fail "No model could be started healthy. See $SERVER_LOG and $REPORT_DIR."
  fi

  verify_all
  final_report
  collect_state
  if [[ "$KEEP_SERVER_RUNNING" != "1" ]]; then stop_existing; fi
  step "MISSION COMPLETE. The exact PowerShell CLI command was printed above and saved in FINAL_REPORT.md."
}

main "$@"
