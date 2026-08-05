#!/usr/bin/env python3
"""vo_render.py — voice lines from script to game asset.

    tools/vo_render.py art_src/audio/vo/scripts/vo_cathedral.tsv            # scratch
    tools/vo_render.py art_src/audio/vo/scripts/vo_cathedral.tsv --final    # ElevenLabs

Two backends on purpose:

  kokoro (default)  local, offline, free, instant. Every line gets a scratch take
                    the moment it is written, so timing, subtitle length and mix
                    can be tested years before the real performance exists.
  eleven (--final)  ElevenLabs. Costs credits, so it only runs for lines whose
                    text has changed since the last final render.

A line is re-rendered when its text changes, tracked by a hash sidecar in
.asset_cache/vo/. Unchanged lines cost nothing on either backend.

Script format (TSV, `#` comments, header row optional):

    id                      character   direction               text
    vo_cantor_intro_01      cantor      strained, still singing  Grace is a load-bearing thing.

Voices are mapped per character in art_src/audio/vo/voices.tsv.
"""
import argparse
import csv
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KOKORO = "/home/lvcky/.local/opt/kokoro"
SAMPLE_RATE = 24000  # what Kokoro emits; audio.sh resamples to 48k on the way in
CACHE = os.path.join(ROOT, ".asset_cache", "vo")
TAKES = os.path.join(ROOT, "art_src", "audio", "vo")
VOICES = os.path.join(TAKES, "voices.tsv")


def read_tsv(path):
    with open(path, newline="", encoding="utf-8") as f:
        rows = [r for r in csv.reader(f, delimiter="\t")
                if r and r[0].strip() and not r[0].lstrip().startswith("#")]
    if rows and rows[0][0].strip().lower() == "id":
        rows = rows[1:]
    return rows


def voice_map():
    """character -> {kokoro, eleven, speed}"""
    if not os.path.exists(VOICES):
        sys.exit(f"vo_render: no voice map at {VOICES}")
    out = {}
    for r in read_tsv(VOICES):
        r += [""] * (4 - len(r))
        out[r[0].strip()] = {
            "kokoro": r[1].strip() or "am_michael",
            "eleven": r[2].strip(),
            "speed": float(r[3].strip() or 1.0),
        }
    return out


def stamp_path(line_id, backend):
    return os.path.join(CACHE, f"{line_id}.{backend}.json")


def needs_render(line_id, backend, text, voice):
    """Cheap re-render check: the take is stale iff its inputs changed."""
    p = stamp_path(line_id, backend)
    if not os.path.exists(p):
        return True
    try:
        old = json.load(open(p))
    except (OSError, json.JSONDecodeError):
        return True
    fresh = old.get("hash") == hashlib.sha256(text.encode()).hexdigest() \
        and old.get("voice") == voice
    return not (fresh and os.path.exists(os.path.join(
        ROOT, "assets", "audio", "vo", f"{line_id}.ogg")))


def write_stamp(line_id, backend, text, voice):
    os.makedirs(CACHE, exist_ok=True)
    json.dump({"hash": hashlib.sha256(text.encode()).hexdigest(), "voice": voice},
              open(stamp_path(line_id, backend), "w"))


BREAK_RE = re.compile(r'<break\s+time="([\d.]+)s"\s*/?>', re.I)


def say(text, voice, speed, wav):
    subprocess.run(
        [f"{KOKORO}/venv/bin/python", f"{KOKORO}/say.py",
         "--voice", voice, "--speed", str(speed), "--out", wav],
        input=text.encode(), check=True, stdout=subprocess.DEVNULL)


def render_kokoro(text, voice, speed, wav):
    """Kokoro has no <break> support and would read the tag aloud, so pauses are
    honoured by synthesising around them and splicing real silence in. Scratch
    timing then matches what the final ElevenLabs take will do, which matters
    because cutscene shot lengths are derived from these durations."""
    parts = BREAK_RE.split(text)          # [text, secs, text, secs, ..., text]
    if len(parts) == 1:
        say(text, voice, speed, wav)
        return

    tmp = os.path.join(CACHE, "seg")
    os.makedirs(tmp, exist_ok=True)
    inputs, labels = [], []
    for i, chunk in enumerate(parts):
        if i % 2 == 0:                    # spoken
            chunk = chunk.strip()
            if not chunk:
                continue
            seg = os.path.join(tmp, f"seg{i}.wav")
            say(chunk, voice, speed, seg)
            inputs += ["-i", seg]
        else:                             # silence, in seconds
            inputs += ["-f", "lavfi", "-t", chunk,
                       "-i", f"anullsrc=r={SAMPLE_RATE}:cl=mono"]
        labels.append(f"[{len(labels)}:a]")

    subprocess.run(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *inputs,
         "-filter_complex",
         "".join(labels) + f"concat=n={len(labels)}:v=0:a=1[a]",
         "-map", "[a]", "-ar", str(SAMPLE_RATE), "-ac", "1", wav],
        check=True)


def render_eleven(text, voice_id, wav):
    key = os.environ.get("ELEVENLABS_API_KEY")
    if not key:
        sys.exit("vo_render: --final needs ELEVENLABS_API_KEY in the environment")
    if not voice_id:
        sys.exit("vo_render: no ElevenLabs voice id for this character in voices.tsv")
    # eleven_multilingual_v2 honours <break> tags; v3 does not (see the vault's
    # Gjallarhorn VO note). Keep the tags working -- pacing is authored in-script.
    body = json.dumps({
        "text": text,
        "model_id": os.environ.get("ELEVENLABS_MODEL", "eleven_multilingual_v2"),
        "voice_settings": {"stability": 0.5, "similarity_boost": 0.75},
    }).encode()
    req = urllib.request.Request(
        f"https://api.elevenlabs.io/v1/text-to-speech/{voice_id}?output_format=mp3_44100_128",
        data=body, method="POST",
        headers={"xi-api-key": key, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=120) as resp, open(wav, "wb") as f:
            f.write(resp.read())
    except urllib.error.HTTPError as e:
        sys.exit(f"vo_render: ElevenLabs {e.code}: {e.read().decode()[:300]}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("scripts", nargs="+")
    ap.add_argument("--final", action="store_true", help="use ElevenLabs, not scratch TTS")
    ap.add_argument("--force", action="store_true", help="re-render even if unchanged")
    ap.add_argument("--only", help="render just this line id")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    backend = "eleven" if args.final else "kokoro"
    voices = voice_map()
    os.makedirs(TAKES, exist_ok=True)
    rendered = skipped = 0

    for script in args.scripts:
        for row in read_tsv(script):
            if len(row) < 4:
                print(f"  skip: malformed row in {script}: {row}", file=sys.stderr)
                continue
            line_id, char, _direction, text = (c.strip() for c in row[:4])
            if args.only and line_id != args.only:
                continue
            if char not in voices:
                sys.exit(f"vo_render: character '{char}' missing from {VOICES}")
            v = voices[char]
            voice = v[backend]

            if not (args.force or needs_render(line_id, backend, text, voice)):
                skipped += 1
                continue
            print(f"  {backend}: {line_id} [{char}/{voice}] {text[:56]}...", flush=True)
            if args.dry_run:
                continue

            ext = "mp3" if backend == "eleven" else "wav"
            take = os.path.join(TAKES, f"{line_id}.{backend}.{ext}")
            if backend == "kokoro":
                render_kokoro(text, voice, v["speed"], take)
            else:
                render_eleven(text, voice, take)
            # One conversion path for all audio, so VO is normalised identically
            # whoever performed it -- a human take drops in here unchanged.
            subprocess.run([os.path.join(ROOT, "tools", "audio.sh"), "vo", take],
                           check=True)
            os.rename(os.path.join(ROOT, "assets", "audio", "vo",
                                   f"{line_id}.{backend}.ogg"),
                      os.path.join(ROOT, "assets", "audio", "vo", f"{line_id}.ogg"))
            write_stamp(line_id, backend, text, voice)
            rendered += 1

    print(f"vo: {rendered} rendered, {skipped} unchanged ({backend})")


if __name__ == "__main__":
    main()
