"""Shared helpers for the benchmarks. Python standard library only."""
import json
import random
import subprocess
import urllib.request

WORDS = (
    "the a of to and in that is was for on with as by at from it his her their this which be have had not "
    "are were been one all would there what so up out if about who get when make can like time just him know "
    "take people into year your good some could them see other than then now look only come its over think "
    "also back after use two how our work first well way even new want because any these give day most us "
    "river market winter engine garden letter village machine history music island station mountain window "
    "doctor council harbor forest kitchen bridge library painter farmer captain journey morning question "
    "silver ancient quiet narrow bright heavy sudden gentle careful distant hidden simple strange"
).split()


def filler(n_chars: int, seed: int) -> str:
    """Deterministic pseudo-text of roughly n_chars characters."""
    rng = random.Random(seed)
    out, size = [], 0
    while size < n_chars:
        s = " ".join(rng.choice(WORDS) for _ in range(rng.randint(8, 18)))
        s = s[0].upper() + s[1:] + ". "
        out.append(s)
        size += len(s)
    return "".join(out)


def generate(url: str, model: str, prompt: str, num_ctx: int, num_predict: int = 256,
             think: bool = False, timeout: int = 3600) -> dict:
    body = {
        "model": model, "prompt": prompt, "stream": False, "think": think, "keep_alive": -1,
        "options": {"num_ctx": num_ctx, "num_predict": num_predict, "temperature": 0, "seed": 1},
    }
    req = urllib.request.Request(f"{url}/api/generate", data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def unload(url: str, model: str) -> None:
    req = urllib.request.Request(f"{url}/api/generate",
                                 data=json.dumps({"model": model, "keep_alive": 0}).encode(),
                                 headers={"Content-Type": "application/json"})
    urllib.request.urlopen(req, timeout=120).read()


def ps(url: str) -> list:
    with urllib.request.urlopen(f"{url}/api/ps", timeout=30) as r:
        return json.load(r).get("models", [])


def gpu_memory() -> list:
    """Memory used per GPU in MiB, plus power draw in W."""
    out = subprocess.run(
        ["nvidia-smi", "--query-gpu=index,memory.used,memory.total,power.draw", "--format=csv,noheader,nounits"],
        capture_output=True, text=True, check=True).stdout
    gpus = []
    for line in out.strip().splitlines():
        i, used, total, power = [x.strip() for x in line.split(",")]
        gpus.append({"gpu": int(i), "used_mib": int(used), "total_mib": int(total),
                     "power_w": float(power) if power.replace(".", "").isdigit() else None})
    return gpus


def chars_per_token(url: str, model: str, num_ctx: int) -> float:
    """Calibrate how many characters of filler make one token for this model's tokenizer."""
    text = filler(20000, seed=999)
    r = generate(url, model, text, num_ctx=num_ctx, num_predict=1)
    return len(text) / max(r.get("prompt_eval_count", 1), 1)


def save(path: str, data) -> None:
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
