# Draws the app icon (the sign-in board's ₹ in dots) at 1024 px. Run from client/: python3 scripts/make_app_icon.py (needs Pillow).
from PIL import Image, ImageDraw, ImageFilter
# The Dot ₹ concept: the sign-in board's ₹ (5×7), white dots with a soft light, on the app's black.
R5 = ['11111', '00010', '11111', '00010', '11100', '00110', '00011']
S = 1024            # final size
SS = 4              # supersampling
N = S * SS
k = N / 220         # the design was drawn in a 220-pt square
pitch = 19 * k
d = pitch * 0.74
ox = (N - 5 * pitch) / 2
oy = (N - 7 * pitch) / 2
ground = (10, 10, 12, 255)

dots = Image.new('L', (N, N), 0)
draw = ImageDraw.Draw(dots)
for r, row in enumerate(R5):
    for c, ch in enumerate(row):
        if ch != '1':
            continue
        cx, cy = ox + (c + 0.5) * pitch, oy + (r + 0.5) * pitch
        draw.ellipse((cx - d / 2, cy - d / 2, cx + d / 2, cy + d / 2), fill=255)

# The halo: CSS box-shadow 0 0 0.9p white at 36% — a blur of roughly half the blur length.
halo = dots.filter(ImageFilter.GaussianBlur(radius=pitch * 0.9 / 2))
halo = halo.point(lambda v: int(v * 0.36))

img = Image.new('RGBA', (N, N), ground)
white = Image.new('RGBA', (N, N), (255, 255, 255, 255))
img = Image.composite(white, img, halo)
img = Image.composite(white, img, dots)
img = img.resize((S, S), Image.LANCZOS).convert('RGB')   # no alpha: App Store icons must be opaque
img.save('Sources/VeyaMoney/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png', optimize=True)
print('ok', img.size, img.mode)
