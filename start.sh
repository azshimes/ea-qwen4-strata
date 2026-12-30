#!/usr/bin/env bash
# Worker start: download the model files, make the Strata pack, start the OpenAI-compatible server.
# Settings (all optional): CONTEXT_SIZE (32768), REASONING_EFFORT (unset = the model's own default, thinking on;
# or none / low / medium / high), STRATA_API_KEY (unset = no key inside the worker; RunPod's own key check protects
# the endpoint), EXTRA_STRATA_ARGS, WORK_DIR (/work, must be local disk with about 45 GB free).
set -euo pipefail
T0=$(date +%s); log() { echo "[ea-qwen4 +$(( $(date +%s) - T0 ))s] $*"; }
W=${WORK_DIR:-/work}; M=$W/models; mkdir -p "$M"
export PORT=${PORT:-8080} PORT_HEALTH=${PORT_HEALTH:-8081}
CTX=${CONTEXT_SIZE:-32768}
HF=https://huggingface.co/FangZhangTNS/Qwen4-35B-A3B-Pruned-Abliterated-EN-Writing-RP-GGUF/resolve/main
CORE=Huihui-Qwen4-35B-A3B-abliterated-V44-EN-k160-Q4_K_M-00001-of-00002.gguf
PLE=Qwen4-35B-A3B-PLE-IQ4_NL-00002-of-00002.gguf
PROF=expert-profile-en-k160.bin
T=/opt/strata/terminal; PY=/opt/venv/bin/python

$PY /opt/ea/health.py &
log 'health check up (204 until the model is ready)'

for f in $CORE $PLE $PROF; do
  if [ -s "$M/$f" ] && [ ! -e "$M/$f.aria2" ]; then continue; fi
  aria2c -q -x16 -s16 -k4M --file-allocation=none -d "$M" -o "$f" "$HF/$f"
done
rm -f "$M"/*.aria2
log 'model files downloaded'

[ -s "$M/trunk40.gguf" ] || $PY $T/tools/qwen4_split_gguf.py --gguf "$M/$CORE" --out "$M/trunk40.gguf" > /dev/null
[ -d "$M/pack" ] || $PY $T/tools/iq_pack.py --gguf "$M/trunk40.gguf" --out "$M/pack" --skip-experts --compat-bf16 > /dev/null
log 'pack ready'

EFFORT=""
[ -n "${REASONING_EFFORT:-}" ] && EFFORT="\"reasoning_effort\": \"$REASONING_EFFORT\","
EXTRA=""
if [ -n "${EXTRA_STRATA_ARGS:-}" ]; then for a in $EXTRA_STRATA_ARGS; do EXTRA="$EXTRA, \"$a\""; done; fi
cat > "$W/strata.json" <<JSON
{"exe": "/opt/strata/bin/strata",
 "args": ["--pack", "$M/pack", "--native", "$M/trunk40.gguf", "--native-dense-gguf", "$M/trunk40.gguf",
          "--ple-gguf", "$M/$PLE", "--expert-profile", "$M/$PROF", "--ple-io", "direct",
          "--expert-cache", "auto", "--prefill", "4096", "--max-context", "$CTX", "--kv", "int8",
          "--resident-experts", "--vram-reserve-mib", "600", "--ram-keep-gib", "2", "--spec", "2"$EXTRA],
 "tokenizer": "$M/pack/tokenizer", $EFFORT "model_name": "qwen4-35b-a3b-en-k160"}
JSON

if [ -n "${STRATA_API_KEY:-}" ]; then KEYARG=(--api-key "$STRATA_API_KEY"); else KEYARG=(--no-api-key); fi
log 'starting the Strata server'
cd $T
PYTHONPATH=$T exec $PY serve/server.py --engine strata --config "$W/strata.json" \
  --host 0.0.0.0 --port "$PORT" "${KEYARG[@]}" --ready-file "$W/ready.json"
