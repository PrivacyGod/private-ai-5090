#!/usr/bin/env python3
"""Speed: time to first token, prompt-reading speed and generation speed, at different conversation sizes.

Example:
  python3 bench_speed.py --model huihui_ai/Qwen3.8-abliterated:27b --ctx 262144 --out speed.json
"""
import argparse
import statistics
import time

from common import chars_per_token, filler, generate, gpu_memory, save

p = argparse.ArgumentParser()
p.add_argument("--url", default="http://127.0.0.1:11500")
p.add_argument("--model", required=True)
p.add_argument("--ctx", type=int, default=262144, help="context window the model is loaded with")
p.add_argument("--fills", default="1000,8000,32000,128000,250000", help="prompt sizes in tokens")
p.add_argument("--gen", type=int, default=256, help="tokens to generate per run")
p.add_argument("--reps", type=int, default=3)
p.add_argument("--out", required=True)
a = p.parse_args()

cpt = chars_per_token(a.url, a.model, a.ctx)
print(f"calibration: {cpt:.2f} chars/token")
rows = []
for fill in [int(x) for x in a.fills.split(",")]:
    if fill + a.gen + 512 > a.ctx:
        print(f"skip {fill}: larger than context {a.ctx}")
        continue
    runs = []
    for rep in range(a.reps):
        # A different seed each run, so Ollama can't reuse a cached prompt.
        prompt = filler(int(fill * cpt), seed=fill * 10 + rep) + \
            "\n\nWrite a short story of about 200 words inspired by the text above."
        t0 = time.time()
        r = generate(a.url, a.model, prompt, num_ctx=a.ctx, num_predict=a.gen)
        wall = time.time() - t0
        mem = gpu_memory()
        runs.append({
            "prompt_tokens": r["prompt_eval_count"],
            "ttft_s": (r.get("load_duration", 0) + r["prompt_eval_duration"]) / 1e9,
            "prefill_tok_s": r["prompt_eval_count"] / (r["prompt_eval_duration"] / 1e9),
            "gen_tokens": r["eval_count"],
            "gen_tok_s": r["eval_count"] / (r["eval_duration"] / 1e9),
            "wall_s": wall,
            "gpu": mem,
        })
        print(f"  fill {r['prompt_eval_count']:>7} tok | first token {runs[-1]['ttft_s']:6.2f}s | "
              f"read {runs[-1]['prefill_tok_s']:8.0f} tok/s | write {runs[-1]['gen_tok_s']:6.1f} tok/s")
    med = lambda k: statistics.median(x[k] for x in runs)
    rows.append({"target_fill": fill, "prompt_tokens": int(med("prompt_tokens")), "ttft_s": med("ttft_s"),
                 "prefill_tok_s": med("prefill_tok_s"), "gen_tok_s": med("gen_tok_s"),
                 "power_w": sum((g["power_w"] or 0) for g in runs[-1]["gpu"]), "runs": runs})

save(a.out, {"model": a.model, "ctx": a.ctx, "chars_per_token": cpt, "rows": rows})
print(f"saved {a.out}")
