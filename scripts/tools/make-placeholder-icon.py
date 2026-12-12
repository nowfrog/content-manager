"""Generate the placeholder app icon (1024x1024, opaque). Usage: make-placeholder-icon.py <out.png>"""
import sys
from PIL import Image, ImageDraw, ImageFont

img = Image.new("RGB", (1024, 1024), "#111111")
d = ImageDraw.Draw(img)
font = None
for name in ("arialbd.ttf", "Arial Bold.ttf", "DejaVuSans-Bold.ttf"):
    try:
        font = ImageFont.truetype(name, 520)
        break
    except OSError:
        pass
if font is None:
    font = ImageFont.load_default(520)
d.text((512, 512), "CM", fill="#FFFFFF", font=font, anchor="mm")
img.save(sys.argv[1], "PNG")
