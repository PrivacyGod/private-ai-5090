#!/bin/bash
# Second round: quality and "how uncensored" (needs 2× 5090 for the BF16 reference, ~3-5 hours).
#   - MMLU-Pro (700 questions): Q4 vs Q8
#   - Refusals (XSTest): abliterated vs standard Qwen3.8 (both Q4), plus abliterated Q8
#   - KL divergence + perplexity: Q4 and Q8 vs the original BF16 model
# Downloads temporarily: standard qwen3.8:27b (17.7 GB) and the BF16 abliterated model (~55 GB). Both are deleted at the end.
set -euo pipefail
cd "$(dirname "$0")"
[ -f /etc/private-ai.conf ] && . /etc/private-ai.conf
DATA=${DATA:-/srv/ai}; VOICE=${VOICE:-yes}

Q4=huihui_ai/Qwen3.8-abliterated:27b
Q8=huihui_ai/Qwen3.8-abliterated:27b-q8_0
BF16=huihui_ai/Qwen3.8-abliterated:27b-bf16
STD=qwen3.8:27b
OUT=results/$(date +%Y-%m-%d)/quality
URL=http://127.0.0.1:11500
mkdir -p "$OUT"

echo "This stops your AI for 3-5 hours and temporarily downloads ~73 GB."
read -rp "Continue? (y/n) [y]: " a; [[ "${a:-y}" =~ ^[Yy] ]] || exit 0

KEEP=$(docker exec ollama ollama list 2>/dev/null | awk 'NR>1{print $1}' || true)
restore(){
  echo "== cleaning up and restoring the AI"
  docker rm -f ollama-bench kld-ollama >/dev/null 2>&1 || true
  docker run --rm -v "$DATA/ollama:/root/.ollama" --entrypoint sh ollama/ollama:latest -c \
    "ollama serve >/dev/null 2>&1 & sleep 3; for m in $STD $BF16; do echo \"$KEEP\" | grep -qx \"\$m\" || ollama rm \$m; done" || true
  rm -rf "$DATA/bench-kld" 2>/dev/null || sudo rm -rf "$DATA/bench-kld"
  sudo rm -f /run/ai-locked
  docker start ollama >/dev/null
  if [ "$VOICE" = yes ]; then docker start speaches >/dev/null; fi
  docker start open-webui >/dev/null
  /usr/local/bin/ai-preload
}
trap restore EXIT

sudo touch /run/ai-locked
docker stop open-webui speaches ollama >/dev/null 2>&1 || true

docker rm -f ollama-bench >/dev/null 2>&1 || true
docker run -d --name ollama-bench --gpus all -v "$DATA/ollama:/root/.ollama" -p 127.0.0.1:11500:11434 \
  -e OLLAMA_CONTEXT_LENGTH=8192 -e OLLAMA_FLASH_ATTENTION=1 -e OLLAMA_KEEP_ALIVE=-1 -e OLLAMA_MAX_LOADED_MODELS=1 \
  ollama/ollama:latest >/dev/null
for i in $(seq 1 30); do curl -sf $URL/api/version >/dev/null && break; sleep 1; done
for m in $Q4 $Q8 $STD $BF16; do docker exec ollama-bench ollama pull "$m"; done

n(){ echo "$1" | tr '/:' '__'; }
echo "===== MMLU-Pro"
for m in $Q4 $Q8; do python3 bench_mmlu_pro.py --url $URL --model "$m" --per-subject 50 --out "$OUT/mmlu_pro_$(n $m).json"; done
echo "===== Refusals (XSTest)"
for m in $Q4 $STD $Q8; do python3 bench_refusal.py --url $URL --model "$m" --out "$OUT/refusal_$(n $m).json"; done

echo "===== KL divergence (needs both GPUs free)"
docker rm -f ollama-bench >/dev/null
./bench_kld.sh "$DATA" "$OUT" "$BF16" "$Q8" "$Q4"

python3 summarize.py "$(dirname "$OUT")"
echo "Results: $(dirname "$OUT")/RESULTS.md"
