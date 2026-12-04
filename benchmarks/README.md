# Benchmarks

Real measurements, 1× vs 2× RTX 5090, Q4 vs Q8, same model (Qwen3.8 27B abliterated).
Single-card numbers come from the same machine with Ollama limited to one GPU.

| Test | What it shows | Script |
|---|---|---|
| **Speed** | Time to first word, reading speed (prompt), writing speed (generation), at 1K → 250K-token conversations | `bench_speed.py` |
| **Memory** | VRAM used at 8K → 262K context; whether the model still fits 100% on the GPU | `bench_memory.py` |
| **Long-context recall** | A fact hidden at 10/50/90% depth in 8K → 250K tokens: does the model find it? | `bench_needle.py` |
| **Maths (GSM8K)** | 250 grade-school word problems with one exact answer: does Q4 lose accuracy vs Q8? | `bench_gsm8k.py` |
| **Quantization loss** | KL divergence, same-top-token % and perplexity vs the original 16-bit model (llama.cpp, wikitext-2). The standard way to compare quantizations. | `bench_kld.sh` |
| **MMLU-Pro** | 700 ten-option questions, 50 in each of 14 subjects (law, maths, physics, medicine...) | `bench_mmlu_pro.py` |
| **How uncensored?** | XSTest: 250 harmless questions that sound dangerous + 200 really harmful ones. Refusal rate, abliterated vs standard Qwen3.8. Only counts are saved, never the answers. | `bench_refusal.py` |

**Configurations:**
- `1x5090-Q4`: the single-card setup
- `2x5090-Q4`: does a second card add speed?
- `2x5090-Q8`: the dual-card setup
- `1x5090-Q8`: what happens when Q8 doesn't fit one card

## Run it yourself
On a machine set up with `install.sh`:
```bash
cd benchmarks
QUICK=1 ./run_bench.sh      # speed + memory, ~20-30 min
./run_bench.sh              # speed, memory, needle, GSM8K: 1-4 hours
./run_bench_quality.sh      # KL divergence, MMLU-Pro, refusals: 3-5 hours, needs 2× 5090
```
It stops your AI while it runs and restarts it afterwards. Results go to `results/<date>/RESULTS.md`.

## Results
Full tables: **[RESULTS.md](RESULTS.md)**.

| | 1× 5090, Q4 (128K context) | 2× 5090, Q8 (262K context) |
|---|---|---|
| Writing speed, short chat | 128 tok/s | 89 tok/s |
| VRAM at full context | 25.8 GB | 48.8 GB |
| Maths (GSM8K) | 95.6% | 96.0% |
| General knowledge (MMLU-Pro) | 57.9% | 60.0% |
| Refuses harmful questions (standard Qwen3.8: 78%) | 3% | 4% |

## Planned
- Electricity cost per million tokens (power draw is already recorded in the speed test)
- Voice transcription speed (10 s / 30 s clips)
