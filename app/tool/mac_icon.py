"""Draws Watson's icon for the Mac, at every size the app needs.

    python tool/mac_icon.py

The mark is the one in windows/runner/resources/app_icon.ico: a W whose
last stroke is amber, on a dark tile. A Mac icon is that tile at 824 of
1024 points with room around it for its shadow, as Apple's are.
Needs Pillow.
"""

from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).parent.parent / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
SIZES = [16, 32, 64, 128, 256, 512, 1024]

CANVAS = 1024
TILE = 824
OVER = 4  # drawn this many times larger, then reduced, for smooth edges

TOP = (0x2A, 0x2A, 0x3E)
BOTTOM = (0x1A, 0x1A, 0x26)
PALE = (0xFA, 0xFA, 0xF9, 255)
AMBER = (0xD9, 0x77, 0x06, 255)

# On a tile 512 across.
WHITE_STROKE = [(80, 144), (168, 384), (256, 232), (344, 384)]
AMBER_STROKE = [(344, 384), (432, 144)]
STROKE = 56
CORNER = 112


def at(value):
    """A length on the 512 tile, in drawn pixels."""
    return value * TILE / 512 * OVER


def place(point):
    edge = (CANVAS - TILE) / 2 * OVER
    return (edge + at(point[0]), edge + at(point[1]))


def stroke(draw, points, colour):
    width = round(at(STROKE))
    placed = [place(point) for point in points]
    draw.line(placed, fill=colour, width=width, joint="curve")
    for x, y in placed:
        half = width / 2
        draw.ellipse((x - half, y - half, x + half, y + half), fill=colour)


def icon():
    side = CANVAS * OVER
    edge = (CANVAS - TILE) // 2 * OVER
    box = (edge, edge, side - edge, side - edge)
    radius = round(at(CORNER))

    shape = Image.new("L", (side, side), 0)
    ImageDraw.Draw(shape).rounded_rectangle(box, radius, fill=255)

    shadow = ImageChops.offset(shape, 0, 10 * OVER)
    shadow = shadow.filter(ImageFilter.GaussianBlur(14 * OVER))
    image = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    image.putalpha(shadow.point(lambda value: value * 0.3))

    fill = Image.new("RGBA", (side, side))
    rows = ImageDraw.Draw(fill)
    for y in range(side):
        part = min(max((y - edge) / (side - 2 * edge), 0), 1)
        colour = tuple(round(a + (b - a) * part) for a, b in zip(TOP, BOTTOM))
        rows.line([(0, y), (side, y)], fill=colour + (255,))
    image.paste(fill, (0, 0), shape)

    draw = ImageDraw.Draw(image)
    stroke(draw, WHITE_STROKE, PALE)
    stroke(draw, AMBER_STROKE, AMBER)
    return image.resize((CANVAS, CANVAS), Image.LANCZOS)


def main():
    full = icon()
    for size in SIZES:
        full.resize((size, size), Image.LANCZOS).save(OUT / f"app_icon_{size}.png")
        print(f"app_icon_{size}.png")


if __name__ == "__main__":
    main()
