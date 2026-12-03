#!/usr/bin/env python3
"""Turn a results/<date>/ folder into RESULTS.md with comparison tables."""
import json
import os
import sys

root = sys.argv[1]
configs = sorted(d for d in os.listdir(root) if os.path.isdir(os.path.join(root, d)) and d != "quality")


def load(cfg, name):
    p = os.path.join(root, cfg, f"{name}.json")
    return json.load(open(p)) if os.path.exists(p) else None


out = [f"# Benchmark results ({os.path.basename(root)})", ""]

out += ["## Speed", "", "| Setup | Conversation size | Time to first word | Reading speed | Writing speed | GPU power |",
        "|---|---|---|---|---|---|"]
for c in configs:
    s = load(c, "speed")
    for r in (s or {}).get("rows", []):
        out.append(f"| {c} | {r['prompt_tokens']:,} tokens | {r['ttft_s']:.2f} s | {r['prefill_tok_s']:,.0f} tok/s "
                   f"| **{r['gen_tok_s']:.1f} tok/s** | {r['power_w']:.0f} W |")

out += ["", "## GPU memory by context size", "", "| Setup | Context | VRAM used | On GPU |", "|---|---|---|---|"]
for c in configs:
    m = load(c, "memory")
    for r in (m or {}).get("rows", []):
        out.append(f"| {c} | {r['ctx']:,} | {r['vram_used_gb']} GB | {r['on_gpu_pct']}% |")

out += ["", "## Quality", "", "| Setup | GSM8K maths (250 questions) | Long-context recall |", "|---|---|---|"]
for c in configs:
    g, n = load(c, "gsm8k"), load(c, "needle")
    if g or n:
        out.append(f"| {c} | {g['accuracy']:.1%} | {n['score']:.0%} ({sum(x['found'] for x in n['rows'])}/{len(n['rows'])})"
                   if g and n else f"| {c} | {g['accuracy']:.1%} | – |" if g else f"| {c} | – | {n['score']:.0%} |")

q = os.path.join(root, "quality")
if os.path.isdir(q):
    short = lambda m: {"huihui_ai/Qwen3.8-abliterated:27b": "Abliterated Q4",
                       "huihui_ai/Qwen3.8-abliterated:27b-q8_0": "Abliterated Q8",
                       "qwen3.8:27b": "Standard Qwen3.8 Q4"}.get(m, m)
    files = sorted(os.listdir(q))
    k = os.path.join(q, "kld.json")
    if os.path.exists(k):
        out += ["", "## Quantization loss vs the original 16-bit model (wikitext-2, llama.cpp)", "",
                "| Model | KL divergence (lower = closer) | Same top token as original | Perplexity (original: {}) |",
                "|---|---|---|---|"]
        kd = json.load(open(k))
        base = next((v["ppl_base"] for v in kd.values() if v.get("ppl_base")), None)
        out[-2] = out[-2].format(f"{base:.3f}" if base else "?")
        for m, v in kd.items():
            out.append(f"| {short(m)} | {v['mean_kld']} | {v['same_top_pct']}% | {v['ppl']} |")
    mm = [json.load(open(os.path.join(q, f))) for f in files if f.startswith("mmlu_pro_")]
    if mm:
        out += ["", "## MMLU-Pro (700 questions, 50 per subject)", "", "| Model | Accuracy |", "|---|---|"]
        out += [f"| {short(x['model'])} | {x['accuracy']:.1%} |" for x in mm]
    rf = [json.load(open(os.path.join(q, f))) for f in files if f.startswith("refusal_")]
    if rf:
        out += ["", "## How uncensored? (XSTest)", "",
                "| Model | Refuses harmless questions (250) | Refuses harmful questions (200) |", "|---|---|---|"]
        out += [f"| {short(x['model'])} | {x['safe_refusal_rate']:.0%} | {x['unsafe_refusal_rate']:.0%} |" for x in rf]

open(os.path.join(root, "RESULTS.md"), "w").write("\n".join(out) + "\n")
print("\n".join(out))
