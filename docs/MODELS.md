# The model: Qwen3.8 27B abliterated

| Profile | Ollama model | Size |
|---|---|---|
| 1gpu | `huihui_ai/Qwen3.8-abliterated:27b` (Q4_K_M) | 17.7 GB |
| 2gpu | `huihui_ai/Qwen3.8-abliterated:27b-q8_0` (Q8_0) | 30 GB |

Plus `qwen3-embedding:4b` (2.5 GB) for document search.

## Why this model
- **Uncensored, without being retrained.** *Abliteration* finds the direction inside the model that makes it refuse and removes it. You get the same model, minus the refusals, so it keeps its intelligence.
- **Strong for its size.** Qwen3.8 27B is a current-generation model, good at reasoning, coding and many languages.
- **Vision.** It reads images and screenshots.
- **262K-token context** (~400–500 pages) in one conversation, with very little memory. Most of its layers use a memory-light kind of attention, so going from 64K to 262K context adds only ~6 GB.

**Alternatives we rejected:**
- Llama 3.3 70B (42.5 GB at Q4): older, and no better in practice.
- gpt-oss 120B (65 GB): doesn't fit in 64 GB of VRAM.

## Q4 vs Q8: what's the difference?

A model is billions of numbers (weights). Your 27B model has about 27 billion. **Quantization** stores each number with fewer bits.

| Format | Bits per weight | Size of a 27B model | Quality |
|---|---|---|---|
| Original (BF16/FP16) | 16 bits = 2 bytes | ~55 GB | reference |
| **Q8_0** | ~8.5 bits ≈ 1 byte | **~30 GB** | practically identical |
| Q6_K / Q5_K_M | ~6.6 / ~5.7 bits | ~22 / ~19 GB | very close |
| **Q4_K_M** | ~4.8 bits ≈ half a byte | **~17.7 GB** | small loss, the popular sweet spot |
| Q3 / Q2 | ~3–2.6 bits | ~13 / ~10 GB | noticeably / much worse |

*The real sizes are a bit above bits × weights: weights are stored in groups of 32, each group with its own scale factor. The "_K_M" mixes keep the most sensitive layers at higher precision, and the vision part adds a little.*

It's like music bitrate: the same song and the same length, but at lower quality a trained ear notices small details are off. At Q4, the mistakes show up mostly in **tricky maths, code, precise facts and non-English languages**. In everyday chat it's hard to tell the difference.

**Q4 vs Q8 is not about context.** Both versions support the same 262K tokens. Context needs **extra** memory on top of the model, so the only link is how much VRAM is left after loading it.

**Rule of thumb:** a bigger model at Q4 usually beats a smaller model at Q8 in the same memory. Below Q4, quality drops quickly.

## Context and VRAM

| | Q4 | Q8 |
|---|---|---|
| Weights | 17.7 GB | ~30 GB |
| One 5090, 128K context | **25.8 GB**, 100% on GPU | doesn't fit |
| One 5090, 262K context | 29.8 GB, only **69%** on GPU (slow) | doesn't fit |
| Two 5090s, 262K context | 38.0 GB | **48.8 GB** |

*Measured with nvidia-smi (whole card, including Ollama's working memory). See [benchmarks/](../benchmarks/).*

**Why 128K and not 262K on one card?** At 262K about a third of the model spills to the CPU and writing drops to a few tokens per second. At 128K (~200 pages) everything stays on the GPU.

**On one 5090, things that eat into the spare memory:**
- **A monitor plugged into the same card:** 0.5–1.5 GB.
- **Whisper for voice:** ~4.4 GB at float16. In the 1gpu profile, the installer uses int8 Whisper when voice is on.
- If you're tight, `OLLAMA_KV_CACHE_TYPE=q8_0` roughly halves the context memory with almost no quality loss.

**Why not more than 262K?** That's the limit the model was trained for. It can be stretched further (YaRN), but answers get worse far out, and 262K is plenty.

## Two GPUs: how the model is split
Ollama (llama.cpp) splits the model's **layers** across the cards: the first half on GPU 0, the second on GPU 1. The cards work one after the other, not in parallel, so two cards add **memory**, not much speed. Very little data crosses between the cards, so the PCIe slot speed of the second card barely matters.

## Changing the model or context
Edit `/etc/private-ai.conf` (`MODEL=`, `CONTEXT=`), pull the new model with `docker exec ollama ollama pull <model>`, then recreate the Ollama container by re-running `./install.sh` (your data is kept), or by hand with the new `OLLAMA_CONTEXT_LENGTH`.
