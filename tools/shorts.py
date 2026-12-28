"""Films, voices and cuts the vertical shorts in tools/shorts.json.  usage: python tools/shorts.py film|cut|sheet [name part]

film: the game plays itself and records picture and sound together (--film). Raw frames go to out/raw and are encoded at once.
cut:  puts the voice from out/voice on it, times the captions to the spoken words, and keeps the game audible underneath.
Voices come from tools/voices.py. Needs ffmpeg and, for cut, faster-whisper.
"""
import difflib, json, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
RAW, VOICE, OUT, FPS = "out/raw", "out/voice", "out/shorts", 30
LEAD, TAIL = 0.25, 1.5
GAME = os.path.abspath("out/bloodgrove" + (".exe" if os.name == "nt" else ""))
for d in (RAW, OUT):
    os.makedirs(d, exist_ok=True)


def run(*a):
    r = subprocess.run(a, capture_output=True, text=True, encoding="utf8", errors="replace")
    if r.returncode:
        sys.exit(f"{a[0]} failed: {r.stderr[-1500:]}\n{r.stdout[-500:]}")
    return r.stdout


def secs(path):
    return float(run("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path))


def film(clip):
    # Every shot is a little longer than its share, so the cut can fall on a sentence.
    share = (secs(f"{VOICE}/{clip['name']}.wav") + LEAD + TAIL) / len(clip["film"])
    for i, args in enumerate(clip["film"]):
        out = f"{RAW}/{clip['name']}-{i}.mp4"
        if os.path.exists(out):
            continue
        want = int(share + 4)
        if args.startswith("still "):
            run("ffmpeg", "-y", "-loglevel", "error", "-loop", "1", "-t", str(want), "-i", args[6:], "-f", "lavfi", "-t", str(want), "-i", "anullsrc=r=48000:cl=stereo", "-vf",
                "crop=ih*9/16:ih,scale=2160:3840,zoompan=z='1+0.0008*on':x='iw/2-iw/zoom/2':y='ih/2-ih/zoom/2':d=1:s=1080x1920:fps=30", "-c:v", "libx264", "-crf", "16", "-c:a", "aac", out)
            continue
        said = run(GAME, "--film", f"{RAW}/x.bgra", "--listen", f"{RAW}/x.wav", "--secs", str(want), "--w", "1080", "--h", "1920", "--clean", *args.split())
        if not os.path.exists(f"{RAW}/x.bgra"):
            sys.exit(said)
        run("ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgr0", "-s", "1080x1920", "-r", str(FPS), "-i", f"{RAW}/x.bgra", "-i", f"{RAW}/x.wav",
            "-c:v", "h264_nvenc", "-preset", "p5", "-cq", "17", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-shortest", out)
        os.remove(f"{RAW}/x.bgra")
        print(out, " ".join(l for l in said.splitlines() if l.startswith("@"))[:200], flush=True)


def timed_words(clip, ear):
    """The words as written, with the times they were heard at."""
    said, _ = ear.transcribe(f"{VOICE}/{clip['name']}.wav", language="en", word_timestamps=True, beam_size=5)
    heard = [w for s in said for w in s.words]
    want = clip["say"].split()
    norm = lambda w: re.sub(r"[^a-z0-9]", "", w.lower())
    a, b = [norm(w) for w in want], [norm(w.word) for w in heard]
    m = difflib.SequenceMatcher(None, a, b, autojunk=False)
    at = [None] * len(want)
    for i, j, n in m.get_matching_blocks():
        for k in range(n):
            at[i + k] = (heard[j + k].start, heard[j + k].end)
    # Words it heard differently get a share of the gap around them.
    end = heard[-1].end
    i = 0
    while i < len(at):
        if at[i] is None:
            j = i
            while j < len(at) and at[j] is None:
                j += 1
            lo = at[i - 1][1] if i else 0.0
            hi = at[j][0] if j < len(at) else end
            for k in range(i, j):
                at[k] = (lo + (hi - lo) * (k - i) / (j - i), lo + (hi - lo) * (k - i + 1) / (j - i))
            i = j
        i += 1
    return want, at, m.ratio()


def stamp(t):
    t = max(t, 0)
    return f"{int(t // 3600)}:{int(t // 60 % 60):02}:{t % 60:05.2f}"


def captions(clip, want, at, total):
    lines, group = [], []
    for i, w in enumerate(want):
        group.append(i)
        long = len(" ".join(want[k] for k in group)) > 15 or len(group) == 4
        if long or w[-1] in ".,?" or i == len(want) - 1:
            lines.append(group)
            group = []
    head = """[Script Info]
PlayResX: 1080
PlayResY: 1920
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, OutlineColour, BackColour, Bold, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV
Style: Say,Alegreya Sans ExtraBold,104,&H00FFFFFF,&H00100C0A,&H80000000,0,1,8,3,5,90,90,0
Style: End,Germania One,150,&H00D8E6EE,&H00100C0A,&H80000000,0,1,6,3,5,60,60,0
[Events]
Format: Layer, Start, End, Style, Text
"""
    out = [head]
    for n, g in enumerate(lines):
        start = at[g[0]][0] + LEAD
        stop = at[lines[n + 1][0]][0] + LEAD if n + 1 < len(lines) else at[g[-1]][1] + LEAD + 0.3
        stop = min(stop, at[g[-1]][1] + LEAD + 0.6)
        # The word being said turns gold.
        for k, i in enumerate(g):
            a = start if k == 0 else at[i][0] + LEAD
            b = stop if k == len(g) - 1 else at[g[k + 1]][0] + LEAD
            if b <= a:
                continue
            text = " ".join(("{\\c&H4AB9F2&}" + want[j] + "{\\c&HFFFFFF&}") if j == i else want[j] for j in g)
            pop = "{\\fscx88\\fscy88\\t(0,90,\\fscx100\\fscy100)}" if k == 0 else ""
            out.append(f"Dialogue: 0,{stamp(a)},{stamp(b)},Say,{{\\pos(540,1400)}}{pop}{text}\n")
    out.append(f"Dialogue: 1,{stamp(total - TAIL + 0.35)},{stamp(total)},End,{{\\pos(540,820)\\fad(160,0)}}BLOODGROVE\n")
    path = f"{OUT}/{clip['name']}.ass"
    open(path, "w", encoding="utf8", newline="\n").write("".join(out))
    return path


def cut(clip, ear):
    name = clip["name"]
    want, at, sure = timed_words(clip, ear)
    total = secs(f"{VOICE}/{name}.wav") + LEAD + TAIL
    ass = captions(clip, want, at, total)
    # A cut falls on the start of the sentence nearest to an even split.
    begins = [at[i][0] + LEAD - 0.06 for i in range(1, len(want)) if want[i - 1][-1] in ".?"]
    n = len(clip["film"])
    marks = [0.0] + [min(begins, key=lambda t: abs(t - total * k / n)) for k in range(1, n)] + [total]
    args, graph = [], []
    for i in range(n):
        src = f"{RAW}/{name}-{i}.mp4"
        long = max(marks[i + 1] - marks[i], 0.5)
        long = min(long, secs(src) - 0.1)
        args += ["-i", src]
        graph.append(f"[{i}:v]trim=0:{long:.3f},setpts=PTS-STARTPTS,scale=w='trunc(1080*(1+0.07*exp(-t*7))/2)*2':h=-2:eval=frame,crop=1080:1920,setsar=1[v{i}];[{i}:a]atrim=0:{long:.3f},asetpts=PTS-STARTPTS,afade=t=in:d=0.05[a{i}]")
    args += ["-i", f"{VOICE}/{name}.wav"]
    graph.append("".join(f"[v{i}][a{i}]" for i in range(n)) + f"concat=n={n}:v=1:a=1[v][g]")
    graph.append(f"[v]ass={ass}:fontsdir=pkg/engine/fonts,format=yuv420p[vo]")
    # The voice sits in a small room, close to the microphone. The game steps back while it speaks.
    graph.append(f"[{n}:a]aresample=48000,highpass=f=75,equalizer=f=250:t=q:w=1:g=-2,equalizer=f=3400:t=q:w=1.2:g=2.5,acompressor=threshold=-20dB:ratio=3.2:attack=6:release=120:makeup=4,aecho=0.9:0.5:23|41:0.07|0.04,"
                 f"aformat=channel_layouts=stereo,adelay={int(LEAD * 1000)}:all=1,apad=whole_dur={total:.3f},asplit[s0][s1]")
    graph.append("[g]loudnorm=I=-19:TP=-2,aresample=48000[g1];[g1][s0]sidechaincompress=threshold=0.03:ratio=7:attack=15:release=350[gd]")
    graph.append(f"[s1]loudnorm=I=-15:TP=-2,aresample=48000[s2];[gd][s2]amix=2:normalize=0,alimiter=limit=0.89,atrim=0:{total:.3f},afade=t=out:st={total - 0.5:.3f}:d=0.5[ao]")
    out = f"{OUT}/{name}.mp4"
    run("ffmpeg", "-y", "-loglevel", "error", *args, "-filter_complex", ";".join(graph), "-map", "[vo]", "-map", "[ao]", "-r", str(FPS), "-c:v", "libx264", "-crf", "20", "-preset", "medium",
        "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", out)
    os.remove(ass)
    print(f"{out} {total:.1f} s, {os.path.getsize(out) // 1048576} MB, heard {sure:.0%} of the script", flush=True)


def main():
    clips = [c for c in json.load(open("tools/shorts.json", encoding="utf8")) if len(sys.argv) < 3 or sys.argv[2] in c["name"]]
    if sys.argv[1] == "film":
        for c in clips:
            film(c)
    elif sys.argv[1] == "cut":
        from faster_whisper import WhisperModel
        ear = WhisperModel("base.en", device="cpu", compute_type="int8")
        for c in clips:
            cut(c, ear)
    else:
        for c in clips:
            run("ffmpeg", "-y", "-loglevel", "error", "-i", f"{OUT}/{c['name']}.mp4", "-vf", "fps=0.5,scale=240:-1,tile=9x1", "-frames:v", "1", f"{OUT}/{c['name']}.png")


main()
