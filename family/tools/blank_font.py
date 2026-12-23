"""Build the font privacy mode sets hidden amounts in (app/assets/tailwind/privacy-mode.css).

Every character it covers is one empty glyph of zero width, so a hidden amount takes no room
and its length can't be guessed. Prints the font as a WOFF data URL. Standard library only:

    python3 family/tools/blank_font.py
"""

import base64
import struct
import zlib

# Latin, Cyrillic, and the punctuation, currency, arrow and maths signs beside amounts.
RANGES = [(0x20, 0x24F), (0x2B0, 0x36F), (0x400, 0x52F), (0x2000, 0x22FF), (0x25A0, 0x25FF)]
UNITS, ASCENT, DESCENT = 1000, 950, -250


def cmap():
    # Format 4. The first glyph is .notdef, which browsers replace from another font, so
    # every character has to point at the second one.
    segments = RANGES + [(0xFFFF, 0xFFFF)]
    count = len(segments)
    ends = b"".join(struct.pack(">H", end) for _, end in segments)
    starts = b"".join(struct.pack(">H", start) for start, _ in segments)
    deltas = b"\0\0" * (count - 1) + struct.pack(">H", 1)
    offsets, glyphs = b"", b""
    for index, (start, end) in enumerate(RANGES):
        offsets += struct.pack(">H", 2 * (count - index) + len(glyphs))
        glyphs += b"\0\1" * (end - start + 1)
    offsets += b"\0\0"
    power = 1
    while power * 2 <= count:
        power *= 2
    search = (count * 2, power * 2, power.bit_length() - 1, (count - power) * 2)
    body = struct.pack(">4H", *search) + ends + b"\0\0" + starts + deltas + offsets + glyphs
    table = struct.pack(">3H", 4, len(body) + 6, 0) + body
    return struct.pack(">HHHHL", 0, 1, 3, 1, 12) + table


def name():
    values = {1: "Blank", 2: "Regular", 3: "Blank 1", 4: "Blank", 5: "Version 1.0", 6: "Blank-Regular"}
    records, strings = b"", b""
    for key, value in values.items():
        text = value.encode("utf-16-be")
        records += struct.pack(">6H", 3, 1, 0x409, key, len(text), len(strings))
        strings += text
    return struct.pack(">3H", 0, len(values), 6 + len(records)) + records + strings


def tables():
    os2 = struct.pack(">HhHHH", 4, 0, 400, 5, 0)
    os2 += struct.pack(">10h", 650, 600, 0, 75, 650, 600, 0, 350, 50, 300) + struct.pack(">h", 0)
    os2 += bytes(10) + struct.pack(">4L", 0x207, 0, 0, 0) + b"NONE"
    os2 += struct.pack(">3H3h2H", 0x40, 0x20, 0x25FF, ASCENT, DESCENT, 0, ASCENT, -DESCENT)
    os2 += struct.pack(">2L", 1, 0) + struct.pack(">2h3H", 500, 700, 0, 0x20, 0)
    return {
        b"OS/2": os2,
        b"cmap": cmap(),
        b"glyf": b"\0\0\0\0",
        b"head": struct.pack(">LLLLHHQQ4hHHhhh", 0x10000, 0x10000, 0, 0x5F0F3CF5, 0, UNITS, 0, 0, 0, 0, 0, 0, 0, 8, 2, 0, 0),
        b"hhea": struct.pack(">L3hH11hH", 0x10000, ASCENT, DESCENT, 0, 0, *([0] * 11), 1),
        b"hmtx": struct.pack(">Hhh", 0, 0, 0),
        b"loca": struct.pack(">3H", 0, 0, 0),
        b"maxp": struct.pack(">L14H", 0x10000, 2, 0, 0, 0, 0, 1, *([0] * 8)),
        b"name": name(),
        b"post": struct.pack(">LLhhLLLLL", 0x30000, 0, -75, 50, 0, 0, 0, 0, 0),
    }


def pad(data):
    return data + b"\0" * (-len(data) % 4)


def checksum(data):
    data = pad(data)
    return sum(struct.unpack(f">{len(data) // 4}L", data)) & 0xFFFFFFFF


def woff():
    fonts = tables()
    count = len(fonts)
    power = 1
    while power * 2 <= count:
        power *= 2
    header = struct.pack(">LHHHH", 0x10000, count, power * 16, power.bit_length() - 1, (count - power) * 16)
    position, directory = 12 + 16 * count, b""
    for tag, data in fonts.items():
        directory += tag + struct.pack(">LLL", checksum(data), position, len(data))
        position += len(pad(data))
    whole = header + directory + b"".join(pad(data) for data in fonts.values())
    head = fonts[b"head"]
    sums = {tag: checksum(data) for tag, data in fonts.items()}
    fonts[b"head"] = head[:8] + struct.pack(">L", (0xB1B0AFBA - checksum(whole)) & 0xFFFFFFFF) + head[12:]

    offset, entries, body = 44 + 20 * count, b"", b""
    for tag, data in fonts.items():
        packed = zlib.compress(data, 9)
        packed = packed if len(packed) < len(data) else data
        entries += tag + struct.pack(">4L", offset + len(body), len(packed), len(data), sums[tag])
        body += pad(packed)
    size = offset + len(body)
    return struct.pack(">4sLLHHLHHLLLLL", b"wOFF", 0x10000, size, count, 0, len(whole), 1, 0, 0, 0, 0, 0, 0) + entries + body


print("data:font/woff;base64," + base64.b64encode(woff()).decode())
