#!/bin/bash
# Third round: the intelligence tests again, with thinking ON (the model reasons step by step before answering).
#   - GSM8K maths (250 questions) and MMLU-Pro (700 questions), Q8 then Q4
# Slower than the thinking-off runs: about 1-2 hours per model. Four questions run at once to save time.
#   MODELS="name1 name2" ./run_bench_think.sh    test other models
set -euo pipefail
cd "$(dirname "$0")"
[ -f /etc/private-ai.conf ] && . /etc/private-ai.conf
DATA=${DATA:-/srv/ai}; VOICE=${VOICE:-yes}
MODELS=${MODELS:-"huihui_ai/Qwen3.8-abliterated:27b-q8_0 huihui_ai/Qwen3.8-abliterated:27b"}
OUT=results/$(date +%Y-%m-%d)/thinking
URL=http://127.0.0.1:11500
PAR=4
mkdir -p "$OUT"

echo "This stops your AI for 2-4 hours."
read -rp "Continue? (y/n) [y]: " a; [[ "${a:-y}" =~ ^[Yy] ]] || exit 0
python3 bench_mmlu_pro.py --fetch-only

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

sudo touch /run/ai-locked
docker stop open-webui speaches ollama >/dev/null 2>&1 || true
docker rm -f ollama-bench >/dev/null 2>&1 || true
docker run -d --name ollama-bench --gpus all -v "$DATA/ollama:/root/.ollama" -p 127.0.0.1:11500:11434 \
  -e OLLAMA_CONTEXT_LENGTH=16384 -e OLLAMA_NUM_PARALLEL=$PAR -e OLLAMA_FLASH_ATTENTION=1 -e OLLAMA_KEEP_ALIVE=-1 \
  -e OLLAMA_MAX_LOADED_MODELS=1 ollama/ollama:latest >/dev/null
for i in $(seq 1 30); do curl -sf $URL/api/version >/dev/null && break; sleep 1; done

n(){ echo "$1" | tr '/:' '__'; }
for m in $MODELS; do
  docker exec ollama-bench ollama pull "$m" >/dev/null
  echo "===== $m, thinking on: GSM8K $(date -u +%H:%M)"
  python3 bench_gsm8k.py --url $URL --model "$m" --n 250 --think --parallel $PAR --out "$OUT/gsm8k_$(n $m).json" || echo "FAILED: GSM8K $m"
  echo "===== $m, thinking on: MMLU-Pro $(date -u +%H:%M)"
  python3 bench_mmlu_pro.py --url $URL --model "$m" --per-subject 50 --think --parallel $PAR --out "$OUT/mmlu_pro_$(n $m).json" || echo "FAILED: MMLU-Pro $m"
done
echo "Results: $OUT"
