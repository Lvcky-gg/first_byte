#!/usr/bin/env python3
"""cutscene_build.py — shot list to in-engine cutscene data (and a trailer cut).

    tools/cutscene_build.py art_src/cutscenes/cut_prologue.tsv
    tools/cutscene_build.py art_src/cutscenes/cut_prologue.tsv --video

raylib ships no video decoder, and adding one to play a 90-second intro is the
wrong trade. So a cutscene is *data the game plays*: still frames (the concept
art, which you are painting anyway) + VO + music + captions, cross-faded by the
engine. It costs one small state, scales to any resolution, is skippable and
re-timeable without re-encoding, and the frames double as marketing art.

`--video` renders the same shot list to an mp4 through ffmpeg. That output is
for trailers and store pages -- the game never loads it.

Shot list format (TSV, `#` comments, header optional):

    shot   image                        dur   vo                      music          caption
    01     cut_prologue_01_horn.png     -     vo_narrator_prologue_01 mus_prologue   The Horn hangs un-sounded.

`dur` of `-` (or empty) means "as long as the VO line takes", read from the
rendered .ogg -- so re-recording a line re-times the cutscene automatically.
"""
import argparse
import csv
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VO_PAD = 0.45      # seconds of air after a line before the cut
FALLBACK_DUR = 4.0  # a silent shot with no explicit duration


def read_tsv(path):
    with open(path, newline="", encoding="utf-8") as f:
        rows = [r for r in csv.reader(f, delimiter="\t")
                if r and r[0].strip() and not r[0].lstrip().startswith("#")]
    if rows and rows[0][0].strip().lower() == "shot":
        rows = rows[1:]
    return rows


def audio_dur(path):
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration",
         "-of", "csv=p=0", path],
        capture_output=True, text=True, check=True).stdout.strip()
    return float(out)


def build(script, want_video):
    name = os.path.splitext(os.path.basename(script))[0]
    shots, missing = [], []

    for row in read_tsv(script):
        row += [""] * (6 - len(row))
        shot, image, dur, vo, music, caption = (c.strip() for c in row[:6])

        img_rel = os.path.join("cutscenes", image)
        if not os.path.exists(os.path.join(ROOT, "assets", "textures", img_rel)):
            missing.append(img_rel)

        seconds = None
        if dur and dur != "-":
            seconds = float(dur)
        elif vo:
            vo_path = os.path.join(ROOT, "assets", "audio", "vo", f"{vo}.ogg")
            if os.path.exists(vo_path):
                seconds = round(audio_dur(vo_path) + VO_PAD, 3)
            else:
                missing.append(f"audio/vo/{vo}.ogg")
        if seconds is None:
            seconds = FALLBACK_DUR

        shots.append({"shot": shot, "image": img_rel, "seconds": seconds,
                      "vo": vo, "music": music, "caption": caption})

    total = round(sum(s["seconds"] for s in shots), 2)
    data = {"id": name, "total_seconds": total, "shots": shots}

    out = os.path.join(ROOT, "assets", "cutscenes", f"{name}.json")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    json.dump(data, open(out, "w"), indent=2)
    print(f"  {name}: {len(shots)} shots, {total}s -> assets/cutscenes/{name}.json")

    for m in sorted(set(missing)):
        # Not fatal: a shot list is written before its art exists, and a
        # cutscene with placeholder frames is still worth timing.
        print(f"  missing (placeholder used at runtime): {m}", file=sys.stderr)

    if want_video:
        render_video(data)
    return data


def render_video(data):
    """Trailer cut: stills with cross-fades over the mixed VO. Marketing only."""
    name = data["id"]
    tmp = os.path.join(ROOT, ".asset_cache", "cutscenes")
    os.makedirs(tmp, exist_ok=True)
    concat = os.path.join(tmp, f"{name}.concat")
    with open(concat, "w") as f:
        for s in data["shots"]:
            img = os.path.join(ROOT, "assets", "textures", s["image"])
            if not os.path.exists(img):
                continue
            f.write(f"file '{img}'\nduration {s['seconds']}\n")
        if data["shots"]:  # concat demuxer needs the last frame repeated
            last = os.path.join(ROOT, "assets", "textures", data["shots"][-1]["image"])
            if os.path.exists(last):
                f.write(f"file '{last}'\n")

    vo_files = [os.path.join(ROOT, "assets", "audio", "vo", f"{s['vo']}.ogg")
                for s in data["shots"] if s["vo"]]
    vo_files = [p for p in vo_files if os.path.exists(p)]
    out = os.path.join(ROOT, ".asset_cache", "cutscenes", f"{name}.mp4")

    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
           "-f", "concat", "-safe", "0", "-i", concat]
    for p in vo_files:
        cmd += ["-i", p]
    vf = "scale=1920:-2:flags=lanczos,pad=1920:1080:(ow-iw)/2:(oh-ih)/2,format=yuv420p"
    if vo_files:
        # Lay the lines end to end; shot durations were derived from them, so
        # concatenation lands each line on its own frame.
        cmd += ["-filter_complex",
                "".join(f"[{i+1}:a]" for i in range(len(vo_files)))
                + f"concat=n={len(vo_files)}:v=0:a=1[a]",
                "-map", "0:v", "-map", "[a]", "-c:a", "aac", "-b:a", "192k"]
    cmd += ["-vf", vf, "-r", "30", "-c:v", "libx264", "-crf", "18",
            "-preset", "slow", out]
    subprocess.run(cmd, check=True)
    print(f"  trailer cut -> {os.path.relpath(out, ROOT)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("scripts", nargs="+")
    ap.add_argument("--video", action="store_true", help="also render an mp4 for trailers")
    args = ap.parse_args()
    for s in args.scripts:
        build(s, args.video)


if __name__ == "__main__":
    main()
