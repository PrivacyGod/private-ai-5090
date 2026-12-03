#!/usr/bin/env python3
"""Long-context recall ("needle in a haystack"): hide one fact at 10%, 50% and 90% depth inside a long
text, then ask for it. Shows whether the big context window is actually usable.

Example:
  python3 bench_needle.py --model huihui_ai/Qwen3.8-abliterated:27b --ctx 262144 --out needle.json
"""
import argparse
import random

from common import chars_per_token, filler, generate, save

p = argparse.ArgumentParser()
p.add_argument("--url", default="http://127.0.0.1:11500")
p.add_argument("--model", required=True)
p.add_argument("--ctx", type=int, default=262144)
p.add_argument("--sizes", default="8000,32000,128000,250000", help="haystack sizes in tokens")
p.add_argument("--depths", default="0.1,0.5,0.9")
p.add_argument("--out", required=True)
a = p.parse_args()

cpt = chars_per_token(a.url, a.model, a.ctx)
rng = random.Random(42)
rows = []
for size in [int(x) for x in a.sizes.split(",")]:
    if size + 1024 > a.ctx:
        print(f"skip {size}: larger than context {a.ctx}")
        continue
    for depth in [float(x) for x in a.depths.split(",")]:
        code = f"{rng.choice(['amber', 'cobalt', 'falcon', 'meadow', 'quartz', 'tundra'])}-{rng.randint(1000, 9999)}"
        hay = filler(int(size * cpt), seed=size + int(depth * 100))
        cut = hay.find(". ", int(len(hay) * depth)) + 2
        text = hay[:cut] + f"The secret code for the vault is {code}. " + hay[cut:]
        q = "\n\nWhat is the secret code for the vault mentioned in the text above? Reply with the code only."
        r = generate(a.url, a.model, text + q, num_ctx=a.ctx, num_predict=32)
        answer = r["response"].strip()
        hit = code in answer
        rows.append({"size": r["prompt_eval_count"], "depth": depth, "code": code, "answer": answer[:80], "found": hit})
        print(f"  {r['prompt_eval_count']:>7} tok, depth {depth:.0%}: {'FOUND' if hit else 'missed'} ({answer[:40]!r})")

score = sum(x["found"] for x in rows) / max(len(rows), 1)
save(a.out, {"model": a.model, "ctx": a.ctx, "score": score, "rows": rows})
print(f"score {score:.0%} — saved {a.out}")
