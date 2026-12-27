"""Scans the QR code in a setup script's output and checks it against docs/pairing-code.md.

Usage: python3 read_code.py OUTPUT_FILE [FIELD=VALUE ...]
Prints the pairing code. Needs numpy and zxing-cpp.
"""

import re
import sys
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import numpy
import zxingcpp

HALVES = {" ": (0, 0), "▀": (1, 0), "▄": (0, 1), "█": (1, 1)}
REQUIRED = {"v", "name", "addr", "user", "os", "fp"}
OPTIONAL = {"port", "screen", "mac"}


def scan(output: str) -> str:
    lines = [line.rstrip("\r") for line in re.sub(r"\x1b\[[0-9;]*m", "", output).split("\n")]
    rows = [line for line in lines if any(c in line for c in "▀▄█") and set(line) <= set(HALVES)]
    if not rows:
        sys.exit("There is no QR code in the output.")
    width = max(map(len, rows))
    dark = [[HALVES[c][half] for c in row.ljust(width)] for row in rows for half in (0, 1)]
    image = numpy.pad(numpy.where(dark, 0, 255).astype(numpy.uint8), 4, constant_values=255)
    codes = zxingcpp.read_barcodes(image.repeat(6, axis=0).repeat(6, axis=1))
    if len(codes) != 1:
        sys.exit(f"Found {len(codes)} readable codes instead of 1.")
    return codes[0].text


def check(code: str, expected: list[str]) -> None:
    address = urlsplit(code)
    assert (address.scheme, address.netloc) == ("pluggedin", "pair"), code
    fields = parse_qs(address.query, keep_blank_values=True, strict_parsing=True)
    assert REQUIRED <= fields.keys() <= REQUIRED | OPTIONAL, fields
    assert all(len(values) == 1 for name, values in fields.items() if name != "fp"), fields
    assert all(re.fullmatch(r"SHA256:[A-Za-z0-9+/]{43}", value) for value in fields["fp"]), fields
    for item in expected:
        name, value = item.split("=", 1)
        assert fields.get(name) == [value], f"{name} is {fields.get(name)}, not {value}"


if __name__ == "__main__":
    text = scan(Path(sys.argv[1]).read_text(encoding="utf-8-sig"))
    check(text, sys.argv[2:])
    print(text)
