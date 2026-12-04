#!/bin/bash
# Quantization loss, the standard way: perplexity and KL divergence vs the original 16-bit model,
# with llama.cpp's llama-perplexity on wikitext-2 (the reference text the llama.cpp community uses).
#
#   KL divergence  how far the quantized model's predictions drift from the original (0 = identical)
#   Same top token % of positions where it picks the same most-likely next token as the original
#   Perplexity     how "surprised" the model is by real text (lower = better)
#
# Usage (GPUs must be free): ./bench_kld.sh <data dir> <out dir> <bf16 model> <quant model>...
# Model names are Ollama names; their GGUF files are read straight from Ollama's model store.
set -euo pipefail
DATA=$1; OUT=$2; BASE=$3; shift 3
IMG=ghcr.io/ggml-org/llama.cpp:full-cuda
WORK=$DATA/bench-kld          # large temporary files (~15 GB), kept inside the vault
CHUNKS=${CHUNKS:-100}         # 100 chunks x 512 tokens of wikitext
mkdir -p "$WORK" "$OUT"
cd "$(dirname "$0")"

if [ ! -f data/wiki.test.raw ]; then
  mkdir -p data
  curl -fsSL -o data/wikitext-2-raw-v1.zip https://huggingface.co/datasets/ggml-org/ci/resolve/main/wikitext-2-raw-v1.zip
  python3 -c "import zipfile; open('data/wiki.test.raw','wb').write(zipfile.ZipFile('data/wikitext-2-raw-v1.zip').read('wikitext-2-raw/wiki.test.raw'))"
fi
docker pull -q "$IMG" >/dev/null
[ "${FETCH_ONLY:-}" ] && exit 0
cp data/wiki.test.raw "$WORK/"

ppl(){ # ppl <gguf> <extra args...>: all layers on the GPUs; if that doesn't fit, let llama.cpp decide
  local m=$1; shift
  local run=(docker run --rm --gpus all -v "$DATA/ollama:/root/.ollama:ro" -v "$WORK:/work" --entrypoint sh "$IMG" -c
    'b=$(command -v llama-perplexity || ls /app/llama-perplexity /app/bin/llama-perplexity 2>/dev/null | head -1); exec "$b" "$@"' sh
    -m "$m" -f /work/wiki.test.raw -c 512 --chunks "$CHUNKS")
  local log; log=$("${run[@]}" -ngl 999 "$@" 2>&1) || true
  if ! grep -q "Final estimate\|Mean PPL" <<<"$log"; then log=$("${run[@]}" "$@" 2>&1) || true; fi
  echo "$log"; }

# Start a throwaway Ollama briefly to look up where each model's GGUF file is.
docker rm -f kld-ollama >/dev/null 2>&1 || true
docker run -d --name kld-ollama -v "$DATA/ollama:/root/.ollama" ollama/ollama:latest >/dev/null; sleep 3
gguf(){ # Ollama model name -> path of its GGUF file
  docker exec kld-ollama ollama show --modelfile "$1" | awk '/^FROM \/root/{print $2; exit}'; }
B=$(gguf "$BASE"); declare -A Q; for m in "$@"; do Q[$m]=$(gguf "$m"); done
docker rm -f kld-ollama >/dev/null

echo "== base: $BASE"
ppl "$B" --kl-divergence-base /work/base.kld | tee "$OUT/kld_base.log" | grep -E "Final estimate|error|failed" || true

for m in "$@"; do
  n=$(echo "$m" | tr '/:' '__')
  echo "== $m"
  ppl "${Q[$m]}" --kl-divergence-base /work/base.kld --kl-divergence | tee "$OUT/kld_$n.log" \
    | grep -E "Mean PPL\(Q\)|Mean +KLD|Same top p|error|failed" || true
done
rm -f "$WORK/base.kld"

python3 - "$OUT" "$@" <<'EOF'
import json, re, sys
out, models = sys.argv[1], sys.argv[2:]
res = {}
for m in models:
    t = open(f"{out}/kld_{m.replace('/', '_').replace(':', '_')}.log").read()
    g = lambda pat: (lambda x: float(x.group(1)) if x else None)(re.search(pat, t))
    res[m] = {"ppl": g(r"Mean PPL\(Q\)\s*:\s*([\d.]+)"), "ppl_base": g(r"Mean PPL\(base\)\s*:\s*([\d.]+)"),
              "mean_kld": g(r"Mean\s+KLD:\s*([\d.]+)"), "same_top_pct": g(r"Same top p:\s*([\d.]+)")}
json.dump(res, open(f"{out}/kld.json", "w"), indent=2)
print(json.dumps(res, indent=2))
EOF
