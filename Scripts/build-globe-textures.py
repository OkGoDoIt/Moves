#!/usr/bin/env python3
"""Cuts NASA's Earth pictures into the four JPEGs the flight video's globe is drawn from.

    python3 -I Scripts/build-globe-textures.py <BlackMarble_2016_3km.jpg> \
        <world.topo.bathy.200408.3x21600x10800.jpg> Moves/YearInReview/FlightFilm

Sources, both NASA and free to use:
  Earth at Night (Black Marble) 2016, 3 km:
    https://assets.science.nasa.gov/content/dam/science/esd/eo/images/imagerecords/144000/144898/BlackMarble_2016_3km.jpg
  Blue Marble Next Generation with topography and bathymetry, August 2004:
    https://assets.science.nasa.gov/content/dam/science/esd/eo/images/bmng/bmng-topography-bathymetry/august/world.topo.bathy.200408.3x21600x10800.jpg

Each picture becomes 8192 x 4096, cut at longitude 0 into a west and an east half, so the
app never decodes more than half of one at a time. Needs Pillow.
"""

import sys

from PIL import Image

SIZE = (8192, 4096)


def cut(source, folder, name, quality):
    Image.MAX_IMAGE_PIXELS = None
    picture = Image.open(source).convert("RGB").resize(SIZE, Image.LANCZOS)
    half = SIZE[0] // 2
    for index, side in enumerate(("West", "East")):
        piece = picture.crop((index * half, 0, (index + 1) * half, SIZE[1]))
        piece.save(f"{folder}/Globe{name}{side}.jpg", quality=quality, subsampling=0 if name == "Night" else 2)


if __name__ == "__main__":
    night, day, folder = sys.argv[1:4]
    cut(night, folder, "Night", 82)
    cut(day, folder, "Day", 80)
