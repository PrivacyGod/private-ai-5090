#!/usr/bin/env python3
"""Memory: how much VRAM the model takes at each context size, and whether it still fits 100% on the GPU(s).

Example:
  python3 bench_memory.py --model huihui_ai/Qwen3.8-abliterated:27b --out memory.json
"""
import argparse
import time

from common import generate, gpu_memory, ps, save, unload

p = argparse.ArgumentParser()
p.add_argument("--url", default="http://127.0.0.1:11500")
p.add_argument("--model", required=True)
p.add_argument("--ctxs", default="8192,32768,65536,131072,262144")
p.add_argument("--out", required=True)
a = p.parse_args()

unload(a.url, a.model)
time.sleep(3)
baseline = gpu_memory()
rows = []
for ctx in [int(x) for x in a.ctxs.split(",")]:
    generate(a.url, a.model, "Hi", num_ctx=ctx, num_predict=1)
    time.sleep(2)
    m = next((x for x in ps(a.url) if x["name"] == a.model), {})
    mem = gpu_memory()
    on_gpu = m.get("size_vram", 0) / m["size"] if m.get("size") else 0
    used_gb = sum(g["used_mib"] - b["used_mib"] for g, b in zip(mem, baseline)) / 1024
    rows.append({"ctx": ctx, "ollama_size_gb": m.get("size", 0) / 1e9, "on_gpu_pct": round(on_gpu * 100),
                 "vram_used_gb": round(used_gb, 1), "per_gpu_mib": [g["used_mib"] for g in mem]})
    print(f"  ctx {ctx:>7}: {used_gb:5.1f} GB VRAM, {on_gpu*100:3.0f}% on GPU, per GPU {rows[-1]['per_gpu_mib']}")
    unload(a.url, a.model)
    time.sleep(3)

save(a.out, {"model": a.model, "baseline": baseline, "rows": rows})
print(f"saved {a.out}")
