#!/usr/bin/env python3
"""Generate the three transparent, hand-faceted rock billboards."""
from __future__ import annotations

import random
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/placeholders/sprites"
SCALE = 4

SHAPES = [
    [(8,97),(12,72),(27,58),(32,34),(53,20),(73,25),(89,12),(112,26),(130,44),(135,67),(141,89),(129,108),(105,115),(81,111),(60,119),(37,111),(19,112)],
    [(5,101),(12,72),(9,52),(26,36),(36,13),(58,21),(73,5),(91,19),(110,14),(123,34),(140,43),(146,70),(138,94),(125,109),(101,112),(78,106),(56,115),(33,109),(17,112)],
    [(4,98),(14,78),(10,57),(27,45),(34,26),(56,17),(72,27),(87,12),(107,24),(127,40),(140,59),(137,80),(143,96),(125,111),(103,107),(82,116),(58,108),(38,114),(20,107)],
]
FACETS = [
    [[(12,72),(32,34),(53,20),(73,25),(62,48),(42,58),(27,79)],[(73,25),(89,12),(112,26),(107,52),(83,61),(62,48)],[(107,52),(112,26),(130,44),(135,67),(109,76),(89,61)],[(27,79),(42,58),(62,48),(83,61),(79,87),(56,103),(28,99)],[(83,61),(107,52),(129,67),(141,89),(129,108),(105,115),(83,95)]],
    [[(12,72),(26,36),(36,13),(58,21),(56,47),(39,69),(20,96)],[(58,21),(73,5),(91,19),(88,50),(66,60),(52,45)],[(91,19),(110,14),(123,34),(114,58),(88,63),(76,48)],[(36,69),(53,47),(67,61),(63,86),(39,99),(19,95)],[(67,61),(89,50),(114,58),(126,80),(118,105),(100,112),(77,103),(58,115),(43,101)]],
    [[(14,78),(27,45),(34,26),(56,17),(72,27),(66,52),(45,69),(22,103)],[(56,17),(72,27),(68,52),(47,69),(33,55)],[(72,27),(87,12),(107,24),(106,46),(87,61),(68,52)],[(107,24),(127,40),(140,59),(120,70),(106,46)],[(37,72),(58,67),(78,76),(77,101),(58,108),(38,114),(20,107)],[(79,61),(102,46),(120,70),(137,80),(143,96),(125,111),(103,107),(82,116),(76,99)]],
]
CRACKS = [
    [[(31,38),(40,42),(48,32)],[(38,57),(46,65),(42,75)],[(73,31),(81,40),(78,51)],[(101,28),(96,40),(104,47)],[(70,69),(77,76),(72,88)],[(110,79),(120,85),(118,96)],[(50,91),(54,100),(47,108)]],
    [[(27,39),(35,43),(40,31)],[(59,26),(67,34),(62,45)],[(80,18),(86,28),(82,38)],[(103,20),(101,33),(108,39)],[(50,66),(59,70),(54,81)],[(91,64),(99,72),(95,82)],[(48,94),(56,99),(48,107)]],
    [[(32,31),(39,35),(35,47)],[(58,23),(66,32),(61,44)],[(91,20),(96,31),(89,40)],[(116,35),(117,48),(125,53)],[(49,76),(59,80),(55,91)],[(92,68),(101,75),(97,86)],[(57,95),(65,101),(59,108)]],
]
SIZES = [(145,123),(150,117),(145,120)]
BASE = [(69,82,95),(73,84,96),(76,87,98)]


def pts(points: list[tuple[int,int]]) -> list[tuple[int,int]]:
    return [(x*SCALE,y*SCALE) for x,y in points]


def draw_gradient(mask: Image.Image, base: tuple[int,int,int], size: tuple[int,int]) -> Image.Image:
    w,h=size
    img=Image.new("RGBA",(w*SCALE,h*SCALE),(0,0,0,0))
    pix=img.load()
    for y in range(h*SCALE):
        t=y/(h*SCALE-1)
        factor=1.18-0.72*t
        c=tuple(max(0,min(255,int(v*factor))) for v in base)+(255,)
        for x in range(w*SCALE):
            if mask.getpixel((x,y)):
                pix[x,y]=c
    return img


def make(index: int) -> None:
    w,h=SIZES[index]
    canvas=Image.new("RGBA",(w*SCALE,h*SCALE),(0,0,0,0))
    mask=Image.new("L",canvas.size,0)
    md=ImageDraw.Draw(mask)
    md.polygon(pts(SHAPES[index]),fill=255)
    canvas=draw_gradient(mask,BASE[index],(w,h))
    draw=ImageDraw.Draw(canvas)
    # Strong, large planar facets establish form at actual game scale.
    colors=[(109,121,132,255),(88,101,114,255),(61,73,85,255),(47,59,71,255),(124,132,138,255)]
    for j,facet in enumerate(FACETS[index]):
        draw.polygon(pts(facet),fill=colors[(j+index)%len(colors)])
        draw.line(pts(facet+[facet[0]]),fill=(24,32,41,170),width=2*SCALE,joint="curve")
    draw.line(pts(SHAPES[index]+[SHAPES[index][0]]),fill=(15,22,30,255),width=2*SCALE,joint="curve")
    # Fine fractures and short edge glints, kept sparse for legibility.
    for line in CRACKS[index]:
        draw.line(pts(line),fill=(177,187,190,180),width=SCALE,joint="curve")
        draw.line([(x*SCALE+SCALE,y*SCALE+SCALE) for x,y in line],fill=(24,31,39,210),width=SCALE,joint="curve")
    # Moss/grit accents only in lower seams, not a bright green outline.
    rng=random.Random(620+index)
    for _ in range(28):
        x=rng.randrange(12,w-10); y=rng.randrange(int(h*.72),h-8)
        if mask.getpixel((x*SCALE,y*SCALE)):
            r=rng.choice([1,1,2])*SCALE
            draw.ellipse((x*SCALE,y*SCALE,x*SCALE+r,y*SCALE+r),fill=(88,103,67,rng.randrange(90,170)))
    canvas.resize((w,h),Image.Resampling.LANCZOS).save(OUT/f"rock_{index+1}.png",optimize=True)


if __name__ == "__main__":
    for i in range(3):
        make(i)
