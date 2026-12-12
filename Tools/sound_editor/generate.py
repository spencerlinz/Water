"""The sound editor's AI sound generator: Stable Audio 3 Small SFX (Stability AI), run in the venv setup_generator.sh
makes. Outside that venv nothing imports this.

  generate.py --check       load the model (fetching it the first time) and make one short test sound
  generate.py --serve       for server.py: one JSON request a line on stdin, one JSON reply a line on stdout
                            request {"prompt", "negative", "seconds", "count", "out"} -> {"files": [...]} or {"error"}

Every take is written as <out>/<k>.wav: 44.1 kHz stereo 32-bit float, as the game's sounds are.
"""
import json
import math
import os
import sys
import time

MODEL = "small-sfx"
RATE = 44100
model = None


def log(*a):
    print(*a, file=sys.stderr, flush=True)


def load():
    global model
    if model is not None:
        return model
    import torch
    from stable_audio_3 import StableAudioModel
    t = time.time()
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    try:
        model = StableAudioModel.from_pretrained(MODEL, device=device)
    except Exception as e:  # an op MPS lacks: the CPU, which the model card says is enough for this one
        log(f"on {device}: {e}; trying the CPU")
        device = "cpu"
        model = StableAudioModel.from_pretrained(MODEL, device=device)
    log(f"Stable Audio 3 {MODEL} loaded on {device} in {time.time() - t:.0f} s")
    return model


def takes_of(audio):
    """The model's output as a list of (channels, samples) float arrays at its own rate, whatever form it comes in."""
    import numpy as np
    import torch
    rate = getattr(model, "sample_rate", None) or getattr(getattr(model, "model", None), "sample_rate", None) or RATE
    if isinstance(audio, tuple) and len(audio) == 2 and isinstance(audio[0], (int, float)):
        rate, audio = audio
    if isinstance(audio, dict):
        rate = audio.get("sample_rate", rate)
        audio = audio.get("audio", audio.get("waveform"))
    if isinstance(audio, (list, tuple)):
        parts = [takes_of(a)[0] for a in audio]
        return [p for ps in parts for p in ps], rate
    if isinstance(audio, torch.Tensor):
        audio = audio.detach().float().cpu().numpy()
    a = np.asarray(audio, dtype=np.float32)
    if a.ndim == 1:
        a = a[None, None]
    elif a.ndim == 2:
        a = a[None] if a.shape[0] <= 2 else a.T[None] if a.shape[1] <= 2 else a[:, None]
    return [x for x in a], rate


def generate(req):
    import numpy as np
    import soundfile
    import torch
    import torchaudio
    m = load()
    count = int(req.get("count", 1))
    seconds = float(req.get("seconds", 3))
    # Asked for a fraction of a second (0.9 s, 1.2 s), the model makes full-scale noise: it is only ever asked for
    # whole seconds (the next one up, 1 at least), and the take cut to the length wanted.
    kw = dict(prompt=req["prompt"], duration=max(1, math.ceil(seconds - 1e-9)))
    if req.get("negative"):
        kw["negative_prompt"] = req["negative"]
    out = req["out"]
    os.makedirs(out, exist_ok=True)
    t = time.time()
    try:
        takes, rate = takes_of(m.generate(**kw, batch_size=count))
    except TypeError:
        takes, rate = [], RATE
    while len(takes) < count:  # one at a time, if it won't do them together
        more, rate = takes_of(m.generate(**kw))
        takes += more
    files = []
    for k, a in enumerate(takes[:count]):
        x = torch.from_numpy(np.ascontiguousarray(a))
        if rate != RATE:
            x = torchaudio.functional.resample(x, int(rate), RATE)
        x = x[:, : int(seconds * RATE)]
        if x.shape[0] == 1:
            x = x.repeat(2, 1)
        peak = float(x.abs().max())
        if peak > 0.99:
            x = x * (0.99 / peak)
        path = os.path.join(out, f"{k}.wav")
        soundfile.write(path, x.T.numpy(), RATE, subtype="FLOAT")
        files.append(path)
    log(f"{len(files)} take(s) of {seconds:g} s in {time.time() - t:.1f} s: {req['prompt'][:80]}")
    return {"files": files}


def main():
    if "--check" in sys.argv:
        out = os.path.expanduser("~/Library/Application Support/Slipstream/sfx-gen/check")
        r = generate({"prompt": "heavy metal footstep of a giant robot on concrete, video game sound effect", "seconds": 2, "count": 1, "out": out})
        print("made", r["files"][0])
        return
    if "--serve" in sys.argv:
        # The replies alone go to stdout: anything the libraries print goes to stderr.
        replies = os.fdopen(os.dup(1), "w", buffering=1)
        os.dup2(2, 1)
        sys.stdout = sys.stderr
        for line in sys.stdin:
            if not line.strip():
                continue
            try:
                reply = generate(json.loads(line))
            except Exception as e:
                import traceback
                traceback.print_exc()
                reply = {"error": f"{type(e).__name__}: {e}"}
            replies.write(json.dumps(reply) + "\n")
            replies.flush()
        return
    print(__doc__)


if __name__ == "__main__":
    main()
