"""Cuts the vertical clips in out/vid into finished shorts with burned captions. Needs ffmpeg.

The frames come from the game itself: --shot out/vid/NAME/f.png --w 1080 --h 1920 --burst N --every 2.
"""
import os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
OUT = "out/shorts"
os.makedirs(OUT, exist_ok=True)
BOLD, HEAD = "pkg/engine/fonts/AlegreyaSans-ExtraBold.ttf", "pkg/engine/fonts/GermaniaOne-Regular.ttf"


def seq(name, start=0, n=60):
    return ("seq", f"out/vid/{name}/f_%02d.png", start, n)


def still(path, n=45, crop=""):
    return ("still", path, crop, n)


# Each cut is a source and the words over it.
SHORTS = {
    "1-made-of-math": [
        (still("docs/before/hunt.png", 66, "crop=ih*9/16:ih:(iw-ih*9/16)/2:0,"), "This is what our\ngame looked like"),
        (seq("b", 0, 60), "This is it now"),
        (seq("h2", 0, 45), "Nobody drew him.\nHe is math"),
        (seq("j2", 0, 30), "Shapes, blended\nand carved by code"),
        (seq("f", 0, 72), "Every model. Every sound.\nThe music too"),
        (seq("c", 60, 60), "Bloodgrove\nWould you play this?"),
    ],
    "2-number-go-up": [
        (seq("a", 0, 60), "Minute one.\nOne axe"),
        (seq("b", 0, 66), "Minute four.\nIt gets loud"),
        (seq("f", 0, 60), "Another realm.\nIt gets worse"),
        (seq("c", 0, 114), "Then you stack everything.\nHundreds of billions a hit"),
    ],
    "3-your-dead-come-back": [
        (seq("a", 0, 48), "In our game, when you\ndie, you stay there"),
        (seq("e2", 0, 75), "Next run, you meet\nwhat is left of you"),
        (seq("e2", 75, 55), "Kill your old self and\nget your best relic back"),
        (seq("d2", 50, 90), "Then the moon\nturns red"),
    ],
    "4-the-ship-remembers": [
        (still("out/vid/s2/s_0.png", 48, "crop=1080:1920:660:0,"), "Everyone starts\nwith a small boat"),
        (still("out/vid/s2/s_1.png", 36, "crop=1080:1920:660:0,"), "Bring silver home.\nShe grows"),
        (still("out/vid/s2/s_2.png", 36, "crop=1080:1920:660:0,"), "Shields. Oars.\nA dragon"),
        (still("out/vid/s2/s_3.png", 36, "crop=1080:1920:660:0,"), "25 upgrades,\nseven ranks"),
        (still("out/vid/s2/s_12.png", 60, "crop=1080:1920:660:0,"), "What would\nyou call her?"),
    ],
}


def make(name, cuts):
    args, graph, labels = [], [], []
    for i, (src, words) in enumerate(cuts):
        note = f"{OUT}/{name}-{i}.txt"
        open(note, "w", encoding="utf8", newline="\n").write(words)
        if src[0] == "seq":
            args += ["-framerate", "30", "-start_number", str(src[2]), "-i", src[1]]
            pic, n = "", src[3]
        else:
            args += ["-loop", "1", "-framerate", "30", "-t", str(src[3] / 30), "-i", src[1]]
            pic, n = src[2], src[3]
        zoom = f"zoompan=z='1+0.0012*on':x='iw/2-iw/zoom/2':y='ih/2-ih/zoom/2':d=1:s=1080x1920:fps=30," if src[0] == "still" else ""
        # Words sit under the notch and above the buttons that the apps draw.
        draw = f"drawtext=fontfile={BOLD}:textfile={note}:fontsize=86:fontcolor=white:borderw=9:bordercolor=black:line_spacing=12:text_align=C:x=(w-text_w)/2:y=h*0.2"
        graph.append(f"[{i}:v]{pic}scale=1080:1920,setsar=1,{zoom}trim=end_frame={n},setpts=PTS-STARTPTS,{draw},format=yuv420p[v{i}]")
        labels.append(f"[v{i}]")
    secs = sum(c[0][3] for c in cuts) / 30
    graph.append("".join(labels) + f"concat=n={len(cuts)}:v=1:a=0[v]")
    k = len(cuts)
    graph.append(f"[{k}:a]atrim=0:{secs},afade=t=out:st={secs - 0.6}:d=0.6,loudnorm=I=-15[a]")
    out = f"{OUT}/{name}.mp4"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *args, "-i", "out/vid/a.wav", "-filter_complex", ";".join(graph), "-map", "[v]", "-map", "[a]", "-r", "30",
                    "-c:v", "libx264", "-crf", "19", "-preset", "slow", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", out], check=True)
    # A light copy for a web page.
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", out, "-vf", "scale=540:-2", "-c:v", "libx264", "-crf", "28", "-preset", "slow", "-c:a", "aac", "-b:a", "80k", "-movflags", "+faststart", f"{OUT}/{name}-web.mp4"], check=True)
    print(f"{out} {secs:.1f} s, {os.path.getsize(out) // 1024} KB")


for n, c in SHORTS.items():
    if len(sys.argv) < 2 or sys.argv[1] in n:
        make(n, c)
