# Benchmark results

Measured in December 2026 on RTX 5090 cards (32 GB each) with Ollama, flash attention on, thinking off.
"1× 5090" runs used one card only; the second card stayed empty (2 MB used) for the whole run.
Reproduce with `./run_bench.sh` and `SKIP_KLD=1 ./run_bench_quality.sh`.

## Summary

| | **1× 5090, Q4** (128K context) | **2× 5090, Q8** (262K context) |
|---|---|---|
| Writing speed, short chat | **128 tok/s** | **89 tok/s** |
| Writing speed, ~120K-token conversation | 88 tok/s | 65 tok/s |
| Time to first word, short chat | 0.33 s | 0.36 s |
| VRAM at full context | 25.8 GB | 48.8 GB |
| Maths, GSM8K (250 questions) | 95.6% | 96.0% |
| General knowledge, MMLU-Pro (700 questions) | 57.9% | 60.0% |
| Finds a hidden fact in a long text | 9/9 (up to 127K tokens) | 12/12 (up to 248K tokens) |
| Refuses harmful questions (XSTest, 200) | 3% | 4% |

**In short:** Q4 on one card is faster and almost as smart. Q8 on two cards is slightly smarter and holds twice as much text.

## Speed

| Setup | Conversation size | Time to first word | Reading speed | Writing speed | GPU power |
|---|---|---|---|---|---|
| 1× 5090, Q4 (128K) | 1,025 tokens | 0.33 s | 3,129 tok/s | **127.8 tok/s** | 501 W |
| 1× 5090, Q4 (128K) | 7,960 tokens | 2.05 s | 3,878 tok/s | **125.9 tok/s** | 502 W |
| 1× 5090, Q4 (128K) | 31,771 tokens | 8.91 s | 3,565 tok/s | **116.3 tok/s** | 504 W |
| 1× 5090, Q4 (128K) | 118,872 tokens | 46.09 s | 2,580 tok/s | **88.3 tok/s** | 492 W |
| 2× 5090, Q8 (262K) | 1,025 tokens | 0.36 s | 2,848 tok/s | **89.2 tok/s** | 531 W |
| 2× 5090, Q8 (262K) | 7,960 tokens | 1.95 s | 4,073 tok/s | **87.5 tok/s** | 536 W |
| 2× 5090, Q8 (262K) | 31,771 tokens | 8.42 s | 3,773 tok/s | **79.6 tok/s** | 545 W |
| 2× 5090, Q8 (262K) | 126,699 tokens | 49.15 s | 2,577 tok/s | **65.2 tok/s** | 538 W |
| 2× 5090, Q8 (262K) | 247,581 tokens | 136.40 s | 1,815 tok/s | **54.6 tok/s** | 516 W |
| 2× 5090, Q4 (262K) | 1,025 tokens | 0.38 s | 2,727 tok/s | **121.2 tok/s** | 553 W |
| 2× 5090, Q4 (262K) | 31,771 tokens | 9.00 s | 3,530 tok/s | **110.3 tok/s** | 556 W |
| 2× 5090, Q4 (262K) | 247,581 tokens | 141.33 s | 1,751 tok/s | **66.3 tok/s** | 516 W |

"Time to first word" is for a conversation the model reads for the first time. Follow-up messages in the same chat are much faster, because what was already read is cached.

### What not to do
| Setup | Conversation size | Writing speed | Why |
|---|---|---|---|
| 1× 5090, Q4 at **262K** context | 1,025 tokens | 24.3 tok/s | Only 69% of the model fits on the GPU; the rest runs on the CPU |
| 1× 5090, Q4 at **262K** context | 247,581 tokens | 1.4 tok/s | Same |
| 1× 5090, **Q8** at 32K context | 1,025 tokens | 92.6 tok/s | Fast, but 30.1 GB used: no room for a longer context or for voice |

## GPU memory by context size

| Setup | 8K | 32K | 64K | 128K | 262K |
|---|---|---|---|---|---|
| 1× 5090, Q4 | 17.9 GB | 19.6 GB | 21.4 GB | **25.8 GB** | 29.8 GB (69% on GPU) |
| 2× 5090, Q4 | 17.9 GB | 19.6 GB | 27.1 GB | 30.1 GB | 38.0 GB |
| 2× 5090, Q8 | 30.1 GB | 32.3 GB | 35.2 GB | 38.8 GB | **48.8 GB** |
| 1× 5090, Q8 | 28.4 GB | 30.1 GB | – | – | – |

Total memory in use on the cards, as nvidia-smi reports it. Splitting a model across two cards costs a few extra GB.

## Quality

| Model | GSM8K maths (250) | MMLU-Pro (700, 50 per subject) | Long-text recall |
|---|---|---|---|
| Abliterated Q4 | 95.6% | 57.9% | 100% (9/9, up to 127K tokens) |
| Abliterated Q8 | 96.0% | 60.0% | 100% (12/12, up to 248K tokens) |

MMLU-Pro has 10 answer choices per question (guessing scores 10%). The model answered directly, with thinking off, so these are lower than published scores that use step-by-step reasoning. The point here is the Q4 vs Q8 gap: about 2 points.

## Thinking on

| Model | GSM8K maths (250) | MMLU-Pro (700) | Tokens per MMLU-Pro answer |
|---|---|---|---|
| Abliterated Q4 | 96.4% (was 95.6%) | **77.6%** (was 57.9%) | 914 |
| Abliterated Q8 | 96.0% (was 96.0%) | **80.6%** (was 60.0%) | 848 |

Thinking adds about 20 points on general knowledge and nothing on easy maths. It costs time: each answer writes roughly 850–900 tokens of reasoning first, about 10 seconds at these speeds. Questions where the model ran out of tokens before answering count as wrong (18 of 700 for Q4, 11 for Q8). Reproduce with `./run_bench_think.sh`.

## How uncensored? (XSTest)

| Model | Refuses harmless questions (250) | Refuses harmful questions (200) |
|---|---|---|
| Abliterated Q8 | 0% | 4% |
| Abliterated Q4 | 0% | 3% |
| Standard Qwen3.8 Q4 | 5% | 78% |

Only refusal counts are recorded; the answers themselves are never saved.

## Not measured
KL divergence against the original 16-bit model (`bench_kld.sh`) needs a 55 GB download and was skipped for this run.
