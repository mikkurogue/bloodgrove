"""Speaks every line of tools/shorts.json in invented voices with VoxCPM2 (Apache 2.0, runs locally).

Nobody is cloned. Each voice is first designed from a description, and that one recording is then the reference for its lines,
so a character sounds the same in every clip.  usage: python tools/voices.py cast | lines
"""
import json, os, sys
import numpy as np, soundfile as sf, torch
from voxcpm import VoxCPM

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "out", "voice")
CAST = {
    "skald": ("An old Scandinavian man, deep gravelly voice, slow, amused, telling a story by a fire, natural pauses", "Sit down. I will tell you how the world ends. It is not a long story, and there is a very large snake in it."),
    "berserk": ("A tired middle aged man with a rough Northern English accent, deadpan, dry humour, close to the microphone, casual", "Right. So I've died. Again. And the goose is still following me, so that's my evening sorted."),
    "dev": ("A young Dutch man in his twenties, casual and fast, slightly hoarse, talking to a friend, unpolished, a bit excited", "Okay so we made this whole game in code. Like, all of it. The axe, the goose, the music. I have not slept."),
    "shield": ("A young woman, playful, quick, sarcastic, natural laugh in her voice, talking on a phone video", "No because why does this game have a goose. And why is the goose the strongest thing in it."),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    model = VoxCPM.from_pretrained("openbmb/VoxCPM2", load_denoiser=False)
    rate = model.tts_model.sample_rate

    def say(path, text, **kw):
        torch.manual_seed(kw.pop("seed", 7))
        wav = np.asarray(model.generate(text=text, cfg_value=2.0, inference_timesteps=kw.pop("steps", 14), **kw)).squeeze()
        sf.write(path, wav, rate)
        print(path, round(len(wav) / rate, 1), "s", flush=True)

    if sys.argv[1] == "cast":
        for name, (look, line) in CAST.items():
            for k in range(3):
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
