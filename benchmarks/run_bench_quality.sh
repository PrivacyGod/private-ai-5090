#!/bin/bash
# Second round: quality and "how uncensored" (needs 2× 5090 for the BF16 reference, ~3-5 hours).
#   - MMLU-Pro (700 questions): Q4 vs Q8
#   - Refusals (XSTest): abliterated vs standard Qwen3.8 (both Q4), plus abliterated Q8
#   - KL divergence + perplexity: Q4 and Q8 vs the original BF16 model
# SKIP_KLD=1 skips the KL divergence test and the 55 GB BF16 download (saves ~3 hours).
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

# Download test data and tools first, while your AI is still running.
echo "== downloading test data"
python3 bench_mmlu_pro.py --fetch-only
python3 bench_refusal.py --fetch-only
[ -n "${SKIP_KLD:-}" ] || FETCH_ONLY=1 ./bench_kld.sh "$DATA" "$OUT" "$BF16"
FINISHED=0

restore(){
  echo "== cleaning up and restoring the AI"
  docker rm -f ollama-bench kld-ollama >/dev/null 2>&1 || true
  # The temporary models are deleted only after a complete run, so a re-run doesn't download 73 GB again.
  if [ "$FINISHED" = 1 ] || [ -n "${CLEAN:-}" ]; then
  docker run --rm -v "$DATA/ollama:/root/.ollama" --entrypoint sh ollama/ollama:latest -c \
    "ollama serve >/dev/null 2>&1 & sleep 3; ollama rm $STD $BF16" >/dev/null 2>&1 || true
  else echo "Run not complete: kept $STD and $BF16 for the next try (CLEAN=1 ./run_bench_quality.sh removes them)."; fi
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
for m in $Q4 $Q8 $STD $([ -n "${SKIP_KLD:-}" ] || echo $BF16); do docker exec ollama-bench ollama pull "$m"; done

n(){ echo "$1" | tr '/:' '__'; }
echo "===== MMLU-Pro"
for m in $Q4 $Q8; do python3 bench_mmlu_pro.py --url $URL --model "$m" --per-subject 50 --out "$OUT/mmlu_pro_$(n $m).json" || echo "FAILED: MMLU-Pro $m"; done
echo "===== Refusals (XSTest)"
for m in $Q4 $STD $Q8; do python3 bench_refusal.py --url $URL --model "$m" --out "$OUT/refusal_$(n $m).json" || echo "FAILED: refusals $m"; done

docker rm -f ollama-bench >/dev/null
if [ -z "${SKIP_KLD:-}" ]; then
  echo "===== KL divergence (needs both GPUs free)"
  ./bench_kld.sh "$DATA" "$OUT" "$BF16" "$Q8" "$Q4" || echo "FAILED: KL divergence"
fi
FINISHED=1

python3 summarize.py "$(dirname "$OUT")"
echo "Results: $(dirname "$OUT")/RESULTS.md"
