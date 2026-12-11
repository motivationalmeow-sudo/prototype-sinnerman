#!/usr/bin/env python3
"""Draw the single-frame hellhound billboard as transparent, layered art."""
from __future__ import annotations

from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/placeholders/sprites/hound.png"
S = 4
W, H = 248, 174


def scaled(points):
    return [(int(x*S), int(y*S)) for x,y in points]


def main() -> None:
    size=(W*S,H*S)
    art=Image.new("RGBA",size,(0,0,0,0))
    d=ImageDraw.Draw(art)
    def poly(points, color, outline=None, width=1):
        p=scaled(points); d.polygon(p,fill=color)
        if outline:
            d.line(p+[p[0]],fill=outline,width=width*S,joint="curve")
    def line(points,color,width=1):
        d.line(scaled(points),fill=color,width=max(1,width*S),joint="curve")
    def ell(box,color,outline=None,width=1):
        b=tuple(int(v*S) for v in box); d.ellipse(b,fill=color,outline=outline,width=width*S if outline else 1)

    # Tail and far legs sit behind the torso to keep the silhouette layered.
    line([(188,118),(207,105),(221,91),(235,82),(240,86)],(25,21,31,255),8)
    poly([(78,139),(91,139),(87,160),(82,167),(69,167),(68,162)],(18,18,25,255),(10,12,18,255),2)
    poly([(159,139),(174,138),(179,160),(174,168),(160,168),(154,163)],(17,17,24,255),(10,12,18,255),2)
    ell((66,160,88,171),(24,22,30,255)); ell((157,160,181,171),(22,21,29,255))

    # Main body with low, predatory back and heavy chest/haunch silhouette.
    body=[(48,129),(52,111),(68,98),(91,91),(119,90),(146,96),(174,103),(192,116),(198,132),(190,147),(171,154),(145,155),(123,151),(98,157),(75,151),(57,145)]
    poly(body,(35,32,45,255),(13,15,22,255),3)
    ell((58,102,112,155),(47,42,57,255)); ell((146,99,197,153),(38,35,49,255))
    # Shadowed belly and cool-lit back planes.
    poly([(57,128),(74,113),(102,103),(137,101),(169,110),(186,122),(157,119),(127,116),(99,121),(74,139)],(71,67,83,255))
    poly([(60,139),(87,143),(113,139),(138,143),(169,138),(190,132),(184,149),(163,154),(140,151),(121,155),(96,156),(74,150)],(21,20,29,255))
    poly([(73,108),(98,98),(130,97),(159,104),(176,112),(151,108),(127,105),(101,108),(80,117)],(112,111,128,210))

    # Near legs have clear joints and cloven dark paws.
    poly([(91,139),(108,141),(103,159),(98,166),(83,165),(84,158)],(48,43,58,255),(16,16,23,255),2)
    poly([(145,139),(161,138),(166,159),(160,167),(146,166),(141,159)],(44,40,54,255),(16,16,23,255),2)
    ell((80,161,104,171),(25,23,32,255)); ell((142,161,169,171),(24,22,31,255))
    line([(87,166),(94,167)],(145,134,145,160),1); line([(150,166),(158,167)],(145,134,145,150),1)

    # Neck ruff and layered mane sweep back from the skull.
    poly([(62,107),(51,91),(62,78),(82,77),(102,91),(94,112),(75,123)],(50,44,62,255),(15,16,23,255),2)
    for x,y,tip in [(83,98,78),(96,95,88),(110,94,82),(124,95,84),(139,99,89)]:
        poly([(x-7,y+7),(x+3,y-3),(tip,y-13),(x+9,y+9)],(39,35,51,255),(18,18,27,255),1)
        line([(x+2,y-1),(tip+1,y-10)],(133,127,145,175),1)

    # Skull, muzzle, and swept horns. The face is deliberately readable facing LEFT.
    poly([(62,85),(52,73),(38,71),(27,78),(23,91),(29,101),(49,104),(67,96)],(29,27,40,255),(11,13,20,255),2)
    poly([(33,82),(20,80),(7,86),(4,94),(13,100),(31,98),(43,91)],(41,36,50,255),(12,13,19,255),2)
    poly([(11,91),(2,93),(6,99),(22,101),(31,96)],(78,70,79,255))
    # Brow ridge, cheek plate, and a pair of swept-back horns.
    poly([(35,72),(45,61),(53,70),(48,83),(39,82)],(56,48,66,255),(15,16,23,255),2)
    poly([(53,73),(68,60),(75,74),(68,87),(55,90)],(38,34,50,255),(14,15,22,255),2)
    poly([(43,67),(40,53),(48,61),(52,71)],(107,99,112,255),(23,21,30,255),1)
    poly([(57,68),(65,51),(67,65),(64,77)],(94,86,104,255),(22,20,29,255),1)
    # Nose, teeth, and scar details.
    ell((4,91,11,98),(12,13,18,255)); poly([(19,97),(24,96),(22,102)],(209,196,177,255))
    line([(33,88),(39,87)],(207,157,132,210),1); line([(38,100),(45,101),(49,98)],(122,87,99,180),1)
    # Eye socket glow is layered under the sharp ember pupil.
    glow=Image.new("RGBA",size,(0,0,0,0)); gd=ImageDraw.Draw(glow)
    gd.ellipse((27*S,79*S,39*S,91*S),fill=(255,69,20,185))
    glow=glow.filter(ImageFilter.GaussianBlur(4*S)); art=Image.alpha_composite(art,glow); d=ImageDraw.Draw(art)
    ell((29,81,37,89),(255,103,37,255)); ell((32,82,35,88),(255,226,153,255))

    # Shoulder plates and ember seams suggest a supernatural hide without clutter.
    poly([(88,105),(101,99),(115,101),(119,111),(107,118),(91,115)],(52,48,64,255),(16,17,24,255),1)
    poly([(124,101),(139,103),(149,110),(143,118),(127,115)],(45,42,58,255),(14,16,23,255),1)
    for pts in [[(96,106),(103,109),(109,107)],[(131,106),(137,111),(143,109)],[(111,124),(118,128),(126,125)],[(71,124),(79,129),(86,126)],[(160,124),(168,128),(174,125)]]:
        line(pts,(130,96,112,185),1)
    for x,y in [(104,101),(116,99),(129,101),(142,105)]:
        ell((x-1,y-1,x+1,y+1),(203,84,43,220))

    # Fine fur strokes and cool edge glints; sparse enough to survive at 1x scale.
    for pts in [[(68,114),(74,119),(70,124)],[(79,115),(85,120),(81,125)],[(151,113),(157,118),(153,123)],[(174,119),(181,124),(177,129)],[(98,128),(105,132),(101,136)],[(133,132),(139,135),(136,139)]]:
        line(pts,(132,128,143,155),1)
    line([(27,78),(34,74),(43,75)],(154,145,158,190),1)
    line([(54,91),(61,94),(68,90)],(107,99,124,170),1)
    # Downsample for clean transparent antialiasing at the original canvas size.
    art.resize((W,H),Image.Resampling.LANCZOS).save(OUT,optimize=True)


if __name__ == "__main__":
    main()
