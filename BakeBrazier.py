"""Bake one 5/8 second loop at 32 Hz in cage-local coordinates."""
from pathlib import Path
from math import sin, exp, tau
from PIL import Image

sheet = Image.new("RGBA", (20*20, 26))
for i in range(20):
    phase = i*tau/20
    for y in range(26):
        h = (25-y)/25
        for x in range(20):
            u = x-9.5
            heat = 0
            for lane in (-1,0,1):
                a = phase*(2+lane) + lane*4 - h*6
                height = .81 - abs(lane)*.21 + .11*sin(a+2)
                width = 3.8*(1-h)**1.3+.35
                dx = u - lane*(4-2*h) - h*(2*sin(a)+sin(phase+8*h))
                heat += exp(-(dx/width)**2)*max(0,min(1,(height-h)*6))
            heat = min(1,heat*.79)*min(1,h*10)
            if heat < .085:
                continue
            heat = round(heat*8)/8
            sheet.putpixel((i*20+x,y),(255,int(35+176*heat),int(68*heat**3),int(205*heat)))
sheet.save(Path(__file__).parent/"runtime/baked/elemental/brazier.png")
