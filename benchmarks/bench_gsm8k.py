#!/usr/bin/env python3
"""Maths reasoning (GSM8K): grade-school word problems with one numeric answer. A quick, objective way
to see whether Q4 loses accuracy compared with Q8. Uses a fixed random sample so runs are comparable.

The dataset (OpenAI, MIT licence) is downloaded once into benchmarks/data/.

Example:
  python3 bench_gsm8k.py --model huihui_ai/Qwen3.8-abliterated:27b --n 250 --out gsm8k.json
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
import random
import re
import urllib.request

from common import generate, save

SRC = "https://raw.githubusercontent.com/openai/grade-school-math/master/grade_school_math/data/test.jsonl"
p = argparse.ArgumentParser()
p.add_argument("--url", default="http://127.0.0.1:11500")
p.add_argument("--model", required=True)
p.add_argument("--n", type=int, default=250)
p.add_argument("--think", action="store_true", help="let the model reason step by step first (slower)")
p.add_argument("--parallel", type=int, default=1, help="questions sent at once (needs OLLAMA_NUM_PARALLEL >= this)")
p.add_argument("--out", required=True)
a = p.parse_args()

cache = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "gsm8k_test.jsonl")
if not os.path.exists(cache):
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    urllib.request.urlretrieve(SRC, cache)
items = [json.loads(l) for l in open(cache)]
items = random.Random(42).sample(items, min(a.n, len(items)))


def number(s):
    nums = re.findall(r"-?\d[\d,]*\.?\d*", s.replace("$", ""))
    return float(nums[-1].replace(",", "").rstrip(".")) if nums else None


def solve(it):
    gold = number(it["answer"].split("####")[-1])
    prompt = (f"{it['question']}\n\nSolve the problem. Show brief working, then finish with a final line "
              f"of the form 'Answer: <number>'.")
    r = generate(a.url, a.model, prompt, num_ctx=8192, num_predict=4096 if a.think else 768, think=a.think)
    text = r["response"]
    m = re.search(r"Answer:\s*(.+)", text)
    pred = number(m.group(1)) if m else number(text)
    ok = pred is not None and gold is not None and abs(pred - gold) < 1e-6
    return {"gold": gold, "pred": pred, "ok": ok, "tokens": r.get("eval_count", 0)}


correct, rows = 0, []
with ThreadPoolExecutor(a.parallel) as pool:
    for i, row in enumerate(pool.map(solve, items), 1):
        correct += row["ok"]
        rows.append(row)
        if i % 25 == 0:
            print(f"  {i}/{len(items)}: {correct / i:.1%}", flush=True)

save(a.out, {"model": a.model, "think": a.think, "n": len(items), "accuracy": correct / len(items),
             "avg_tokens": sum(r["tokens"] for r in rows) / len(rows), "rows": rows})
print(f"accuracy {correct / len(items):.1%} — saved {a.out}")
