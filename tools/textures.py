#!/usr/bin/env python3
"""textures.py — source art to runtime textures.

    tools/textures.py art_src/textures/chr_cantor_albedo.png
    tools/textures.py --orm ao.png rough.png metal.png --out chr_cantor_orm.png
    tools/textures.py --concept art_src/concept/_approved/cathedral_nave.png \
                      --out cutscenes/cut_prologue_02_nave.png

Three jobs, one tool:

  default   clamp to the budget size, strip metadata, write PNG to assets/textures/
  --orm     pack occlusion/roughness/metallic into R/G/B of one texture -- three
            source maps become one sampler, which is what the shader wants
  --concept promote an approved concept painting to a runtime texture (cutscene
            frame, loading screen, menu art) at 16:9

Size budgets follow the filename prefix, same table as the model exporter.
stb_image (what raylib uses) reads PNG fine; compressed GPU formats (KTX2/BC7)
are a later optimisation and would slot in right here.
"""
import argparse
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures")

MAX_PX = {"chr_": 2048, "wpn_": 1024, "prp_": 1024, "env_": 1024,
          "vfx_": 512, "ui_": 512}
DEFAULT_MAX = 1024
CONCEPT_MAX = 1920  # cutscene/menu frames: 16:9, no bigger than the window


def budget(name):
    for p, px in MAX_PX.items():
        if name.startswith(p):
            return px
    return DEFAULT_MAX


def magick(args):
    subprocess.run(["magick", *args], check=True)


def convert(src, out_rel, max_px, letterbox=False):
    out = os.path.join(OUT, out_rel)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    args = [src, "-auto-orient", "-strip"]
    if letterbox:
        args += ["-resize", f"{max_px}x{max_px*9//16}^",
                 "-gravity", "center", "-extent", f"{max_px}x{max_px*9//16}"]
    else:
        # `>` only shrinks: never upscale a source, that just wastes VRAM.
        args += ["-resize", f"{max_px}x{max_px}>"]
    magick([*args, "-define", "png:color-type=6", out])

    size = subprocess.run(["magick", "identify", "-format", "%wx%h", out],
                          capture_output=True, text=True, check=True).stdout
    print(f"  {out_rel}: {size}  {os.path.getsize(out)//1024}K")


def pack_orm(ao, rough, metal, out_rel):
    """AO->R, roughness->G, metallic->B. One fetch instead of three."""
    out = os.path.join(OUT, out_rel)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    magick([ao, rough, metal, "-channel", "RGB", "-combine",
            "-colorspace", "sRGB", out])
    print(f"  {out_rel}: packed ORM")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("sources", nargs="*")
    ap.add_argument("--orm", nargs=3, metavar=("AO", "ROUGH", "METAL"))
    ap.add_argument("--concept", metavar="IMG")
    ap.add_argument("--out", help="output path relative to assets/textures/")
    args = ap.parse_args()

    if args.orm:
        if not args.out:
            sys.exit("textures.py: --orm needs --out")
        pack_orm(*args.orm, args.out)
        return

    if args.concept:
        out = args.out or os.path.basename(args.concept)
        convert(args.concept, out, CONCEPT_MAX, letterbox=True)
        return

    if not args.sources:
        sys.exit("textures.py: nothing to do")
    for src in args.sources:
        name = os.path.basename(src)
        convert(src, args.out or os.path.splitext(name)[0] + ".png",
                budget(os.path.splitext(name)[0]))


if __name__ == "__main__":
    main()
