"""Draws media/logo-400.png: an auctioneer's gavel over its block, with a coin."""
import math
import os
from PIL import Image, ImageDraw

S = 4  # drawn this much larger, then scaled down for smooth edges
SIZE = 400
OUTLINE = "#33231b"
image = Image.new("RGBA", (SIZE * S, SIZE * S), (0, 0, 0, 0))
draw = ImageDraw.Draw(image)


def curve(points, steps=24):
    """Points through a closed shape of (x, y) corners and cubic curves ((c1), (c2), (end))."""
    path = [points[0]]
    for part in points[1:]:
        if isinstance(part[0], tuple):
            (x0, y0), (x1, y1), (x2, y2), (x3, y3) = path[-1], *part
            for i in range(1, steps + 1):
                t = i / steps
                u = 1 - t
                path.append((u**3 * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t**3 * x3,
                             u**3 * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t**3 * y3))
        else:
            path.append(part)
    return path


def scaled(points):
    return [(x * S, y * S) for x, y in points]


def line(points, color, width):
    points = scaled(points)
    draw.line(points, fill=color, width=round(width * S), joint="curve")
    r = width * S / 2
    for x, y in (points[0], points[-1]):
        draw.ellipse((x - r, y - r, x + r, y + r), fill=color)


def shape(points, fill, outline=6):
    path = curve(points)
    draw.polygon(scaled(path), fill=fill)
    if outline:
        line(path + path[:2], OUTLINE, outline)


def circle(x, y, r, fill):
    draw.ellipse(((x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S), fill=fill)


# The frame all our logos have
draw.rounded_rectangle((0, 0, SIZE * S - 1, SIZE * S - 1), 56 * S, fill="#969696")
draw.rounded_rectangle((18 * S, 18 * S, 382 * S - 1, 382 * S - 1), 38 * S, fill="#121212")

# Gavel: drawn upright, then turned about the middle of its head
def turned(points, angle=-38, cx=172, cy=196):
    a = math.radians(angle)
    return [(cx + (x - cx) * math.cos(a) - (y - cy) * math.sin(a), cy + (x - cx) * math.sin(a) + (y - cy) * math.cos(a)) for x, y in points]


def block(x0, y0, x1, y1, fill):
    shape(turned([(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)]), fill)


block(164, 230, 182, 372, "#96642f")
block(118, 162, 228, 232, "#b07a42")
draw.polygon(scaled(turned([(121, 212), (225, 212), (225, 229), (121, 229)])), fill="#96642f")
block(98, 152, 122, 242, "#d9a566")
block(224, 152, 248, 242, "#d9a566")

# Sounding block
shape([(196, 322), (330, 322), (330, 352), (196, 352), (196, 322)], "#96642f")
shape([(212, 296), (314, 296), (314, 322), (212, 322), (212, 296)], "#d9a566")

# Coin, the same as Profession Sage's
circle(284, 122, 61, OUTLINE)
circle(284, 122, 56, "#b8860b")
circle(284, 122, 48, "#ffd200")
circle(284, 122, 33, "#c99700")
circle(284, 122, 27, "#ffd200")
circle(264, 98, 9, "#fff0a0")

out = os.path.join(os.path.dirname(__file__), "..", "media", "logo-400.png")
image.resize((SIZE, SIZE), Image.LANCZOS).save(out)
