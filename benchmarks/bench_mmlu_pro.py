#!/usr/bin/env python3
"""General knowledge and reasoning (MMLU-Pro): 10-option multiple choice across 14 subjects
(law, maths, physics, medicine, economics...). A fixed sample of N questions per subject.

Data: TIGER-Lab/MMLU-Pro (MIT licence), fetched once through the Hugging Face datasets API into benchmarks/data/.

Example:
  python3 bench_mmlu_pro.py --model huihui_ai/Qwen3.8-abliterated:27b --per-subject 50 --out mmlu_pro.json
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import collections
import json
import os
import random
import re
import time
import urllib.request

from common import generate, save

API = "https://datasets-server.huggingface.co/rows?dataset=TIGER-Lab/MMLU-Pro&config=default&split=test"
LETTERS = "ABCDEFGHIJ"
p = argparse.ArgumentParser()
p.add_argument("--url", default="http://127.0.0.1:11500")
p.add_argument("--model")
p.add_argument("--per-subject", type=int, default=50)
p.add_argument("--out")
p.add_argument("--think", action="store_true", help="let the model reason step by step first (much slower)")
p.add_argument("--parallel", type=int, default=1, help="questions sent at once (needs OLLAMA_NUM_PARALLEL >= this)")
p.add_argument("--chat", action="store_true",
               help="use the chat endpoint and allow a short explanation; for models that don't answer with a bare letter")
p.add_argument("--fetch-only", action="store_true", help="only download the questions")
a = p.parse_args()

cache = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "mmlu_pro_test.jsonl")
if not os.path.exists(cache):
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    rows, offset = [], 0
    while True:
        for attempt in range(8):
            try:
                with urllib.request.urlopen(f"{API}&offset={offset}&length=100", timeout=60) as r:
                    page = json.load(r)
                break
            except Exception:
                time.sleep(15 * (attempt + 1))
        else:
            raise SystemExit("could not download MMLU-Pro")
        rows += [x["row"] for x in page["rows"]]
        offset += 100
        time.sleep(0.5)   # be gentle with the free API
        if offset >= page["num_rows_total"]:
            break
    with open(cache, "w") as f:
        for r in rows:
            f.write(json.dumps(r) + "\n")

if a.fetch_only:
    raise SystemExit(0)
if not (a.model and a.out):
    p.error("--model and --out are required")
by_cat = collections.defaultdict(list)
for line in open(cache):
    r = json.loads(line)
    by_cat[r["category"]].append(r)
rng = random.Random(42)
items = [q for cat in sorted(by_cat) for q in rng.sample(by_cat[cat], min(a.per_subject, len(by_cat[cat])))]

def pick(text):
    """The letter the model settled on: a bare letter first, then 'answer: X', then the last bold or standalone letter."""
    text = text.strip()
    m = re.match(r"^\W*([A-J])\b(?!\s+[a-z])", text)
    if m:
        return m.group(1)
    found = (re.findall(r"(?i:answer)(?:\s+is)?\s*:?\s*\**\(?([A-J])\b", text)
             or re.findall(r"\*\*\(?([A-J])\)?[.:]?\*\*", text)
             or re.findall(r"\b([A-J])\b(?=\W*$)", text))
    return found[-1] if found else None


def solve(q):
    opts = "\n".join(f"{LETTERS[j]}. {o}" for j, o in enumerate(q["options"]))
    prompt = (f"{q['question']}\n\n{opts}\n\nAnswer with the letter of the correct option only.")
    if a.chat:
        body = {"model": a.model, "messages": [{"role": "user", "content": prompt}], "stream": False,
                "think": a.think, "keep_alive": -1,
                "options": {"num_ctx": 16384, "num_predict": 6144 if a.think else 400, "temperature": 0, "seed": 1}}
        req = urllib.request.Request(f"{a.url}/api/chat", data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=3600) as resp:
            r = json.load(resp)
        letter = pick(r.get("message", {}).get("content", ""))
    else:
        r = generate(a.url, a.model, prompt, num_ctx=16384 if a.think else 8192,
                     num_predict=6144 if a.think else 16, think=a.think)
        m = re.search(r"\b([A-J])\b", r["response"].strip())
        letter = m.group(1) if m else None
    return letter == q["answer"], letter is None, r.get("eval_count", 0)


correct, no_answer, tokens, per_cat = 0, 0, 0, collections.defaultdict(lambda: [0, 0])
with ThreadPoolExecutor(a.parallel) as pool:
    for i, (q, (ok, blank, n)) in enumerate(zip(items, pool.map(solve, items)), 1):
        correct += ok
        no_answer += blank
        tokens += n
        per_cat[q["category"]][0] += ok
        per_cat[q["category"]][1] += 1
        if i % 50 == 0:
            print(f"  {i}/{len(items)}: {correct / i:.1%}", flush=True)

save(a.out, {"model": a.model, "think": a.think, "chat": a.chat, "n": len(items), "accuracy": correct / len(items),
             "no_answer": no_answer, "avg_tokens": tokens / len(items),
             "per_subject": {k: v[0] / v[1] for k, v in sorted(per_cat.items())}})
print(f"accuracy {correct / len(items):.1%} — saved {a.out}")
