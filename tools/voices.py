"""Speaks every line of tools/shorts.json in invented voices with VoxCPM2 (Apache 2.0, runs locally).

Nobody is cloned. Each voice is first designed from a description, and that one recording is then the reference for its lines,
so a character sounds the same in every clip.  usage: python tools/voices.py cast | lines
"""
import json, os, sys
import numpy as np, soundfile as sf, torch
from voxcpm import VoxCPM
from voxcpm.modules.minicpm4.model import MiniCPMModel

# A clip is under 300 steps. Room for 8192 pushes the model out of a 6 GB card and makes it three times slower.
_cache = MiniCPMModel.setup_cache
MiniCPMModel.setup_cache = lambda self, batch, length, *a, **k: _cache(self, batch, min(length, 900), *a, **k)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "out", "voice")
CAST = {
    "skald": ("An old Scandinavian man, deep gravelly voice, slow, amused, telling a story by a fire, natural pauses", "Sit down. I will tell you how the world ends. It is not a long story, and there is a very large snake in it."),
    "berserk": ("A big tired man of fifty, deep rough male voice, Northern English accent, deadpan, dry humour, mumbling a little, close to the microphone", "Right. So I've died. Again. And the goose is still following me, so that's my evening sorted."),
    "dev": ("A man around thirty, low relaxed male voice, slight Dutch accent, casual, talking to a friend across a table, unpolished", "Okay so we made this whole game in code. Like, all of it. The axe, the goose, the music. I have not slept."),
    "shield": ("A young woman, playful, quick, sarcastic, natural laugh in her voice, talking on a phone video", "No because why does this game have a goose. And why is the goose the strongest thing in it."),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    model = VoxCPM.from_pretrained("openbmb/VoxCPM2", load_denoiser=False)
    rate = model.tts_model.sample_rate
    print(f"{torch.cuda.memory_allocated() / 2**30:.1f} GB in use, {torch.cuda.memory_reserved() / 2**30:.1f} held", flush=True)

    def say(path, text, **kw):
        torch.manual_seed(kw.pop("seed", 7))
        wav = np.asarray(model.generate(text=text, cfg_value=2.0, inference_timesteps=kw.pop("steps", 9), **kw)).squeeze()
        sf.write(path, wav, rate)
        print(path, round(len(wav) / rate, 1), "s", flush=True)

    if sys.argv[1] == "cast":
        for name, (look, line) in CAST.items():
            for k in range(3):
                if os.path.exists(f"{OUT}/cast-{name}-{k}.wav"):
                    continue
                say(f"{OUT}/cast-{name}-{k}.wav", f"({look}){line}", seed=11 + k)
        return
    pick = json.load(open(f"{OUT}/pick.json"))
    for clip in json.load(open(os.path.join(ROOT, "tools", "shorts.json"), encoding="utf8")):
        path = f"{OUT}/{clip['name']}.wav"
        if clip.get("say") and not os.path.exists(path):
            who = clip["who"]
            ref = f"{OUT}/cast-{who}-{pick[who]}.wav"
            style = f"({clip['mood']})" if clip.get("mood") else ""
            say(path, style + clip["say"], reference_wav_path=ref)


main()
