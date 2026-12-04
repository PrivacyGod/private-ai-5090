#!/bin/bash
# Runs the full benchmark suite on a machine set up with install.sh.
# It temporarily stops the AI (the benchmarks need the GPUs to themselves), runs a separate
# "ollama-bench" container per configuration, then starts everything again.
#
#   ./run_bench.sh            all configurations your hardware supports
#   QUICK=1 ./run_bench.sh    speed + memory only (about 20-30 min)
#   ONLY=1x5090-Q4 ./run_bench.sh   just one configuration
#
# Results: benchmarks/results/<date>/<config>/*.json and RESULTS.md
set -euo pipefail
cd "$(dirname "$0")"
[ -f /etc/private-ai.conf ] && . /etc/private-ai.conf
DATA=${DATA:-/srv/ai}; VOICE=${VOICE:-yes}

Q4=huihui_ai/Qwen3.8-abliterated:27b
Q8=huihui_ai/Qwen3.8-abliterated:27b-q8_0
GPUS=$(nvidia-smi -L | wc -l)
OUT=results/$(date +%Y-%m-%d)
URL=http://127.0.0.1:11500
mkdir -p "$OUT"

# name | gpus | model | context | speed fills | run quality tests?
# One 5090 + Q4 runs at 131072: at 262144 about a third of the model spills to the CPU and it gets ~5x slower.
CONFIGS=("1x5090-Q4|0|$Q4|131072|1000,8000,32000,120000|yes")
if [ "$GPUS" -ge 2 ]; then
  CONFIGS+=("2x5090-Q4|all|$Q4|262144|1000,8000,32000,128000,250000|no"
            "2x5090-Q8|all|$Q8|262144|1000,8000,32000,128000,250000|yes"
            "1x5090-Q8|0|$Q8|32768|1000,8000|no")   # shows what happens when Q8 doesn't fit one card
fi

echo "This stops your AI for the duration of the benchmarks (1-4 hours, ~20-30 min with QUICK=1)."
read -rp "Continue? (y/n) [y]: " a; [[ "${a:-y}" =~ ^[Yy] ]] || exit 0

restore(){
  echo "== restoring the AI"
  docker rm -f ollama-bench >/dev/null 2>&1 || true
  sudo rm -f /run/ai-locked
  docker start ollama >/dev/null
  if [ "$VOICE" = yes ]; then docker start speaches >/dev/null; fi
  docker start open-webui >/dev/null
  /usr/local/bin/ai-preload
}
trap restore EXIT

sudo touch /run/ai-locked   # pause the watchdog
docker stop open-webui speaches ollama >/dev/null 2>&1 || true

bench_ctr(){ # bench_ctr <gpus> <context>
  docker rm -f ollama-bench >/dev/null 2>&1 || true
  local g=(--gpus all); [ "$1" != all ] && g=(--gpus "\"device=$1\"")
  docker run -d --name ollama-bench "${g[@]}" -v "$DATA/ollama:/root/.ollama" -p 127.0.0.1:11500:11434 \
    -e OLLAMA_CONTEXT_LENGTH="$2" -e OLLAMA_FLASH_ATTENTION=1 -e OLLAMA_KEEP_ALIVE=-1 ollama/ollama:latest >/dev/null
  for i in $(seq 1 30); do curl -sf $URL/api/version >/dev/null && return; sleep 1; done
}

# Make sure both models are downloaded (Q4 is 17.7 GB, Q8 is 30 GB).
bench_ctr all 8192
for m in $Q4 $([ "$GPUS" -ge 2 ] && echo $Q8); do docker exec ollama-bench ollama pull "$m"; done

for c in "${CONFIGS[@]}"; do
  IFS='|' read -r name gpus model ctx fills quality <<<"$c"
  [ -n "${ONLY:-}" ] && [ "$name" != "$ONLY" ] && continue
  echo; echo "===== $name ($model, GPUs: $gpus, context $ctx)"
  mkdir -p "$OUT/$name"
  bench_ctr "$gpus" "$ctx"
  python3 bench_memory.py --url $URL --model "$model" \
    --ctxs "$([ "$name" = 1x5090-Q8 ] && echo 8192,32768 || echo 8192,32768,65536,131072,262144)" \
    --out "$OUT/$name/memory.json"
  python3 bench_speed.py --url $URL --model "$model" --ctx "$ctx" --fills "$fills" --out "$OUT/$name/speed.json"
  if [ -z "${QUICK:-}" ] && [ "$quality" = yes ]; then
    python3 bench_needle.py --url $URL --model "$model" --ctx "$ctx" --out "$OUT/$name/needle.json"
    python3 bench_gsm8k.py  --url $URL --model "$model" --n 250 --out "$OUT/$name/gsm8k.json"
  fi
done

python3 summarize.py "$OUT"
echo "Results: $OUT/RESULTS.md"
