#!/usr/bin/env python3
# ikOS - a small multitasking kernel in the ik language for 8-bit AVR.
# Copyright (C) 2026 The ikOS Authors
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that the compiler's statics end below the hand-placed kernel state.

The compiler places file-scope variables (and SRAM string literals) from the
bottom of SRAM upward; kernel/memory.ik places kernel state from BSS_BASE
upward. Reads the `SRAM_BYTES=` line of `ik8b build --report`, the `target`
line of boot.ik and that target's BSS_BASE from kernel/memory.ik, and fails if the two
regions overlap.

    tools/check_sram.py build/report.txt boot.ik
"""

import os
import re
import sys

SRAM_START = {"atmega32": 0x0060, "atmega328p": 0x0100}


def main(argv):
    if len(argv) != 3:
        print(__doc__.strip().splitlines()[-1].strip(), file=sys.stderr)
        return 2
    report, boot = argv[1], argv[2]
    with open(report) as f:
        m = re.search(r"^SRAM_BYTES=(\d+)", f.read(), re.M)
    if not m:
        print(f"check_sram: no SRAM_BYTES line in {report}", file=sys.stderr)
        return 1
    with open(boot) as f:
        t = re.search(r"^target\s+(\S+)", f.read(), re.M)
    target = t.group(1) if t else None
    if target not in SRAM_START:
        print(f"check_sram: no SRAM start known for target '{target}'", file=sys.stderr)
        return 1
    mem = os.path.join(os.path.dirname(os.path.abspath(boot)), "kernel", "memory.ik")
    with open(mem) as f:
        text = f.read()
    # The map is a `? target == <t> { ... }` block per target.
    blk = re.search(r"^\? target == " + re.escape(target) + r" \{\n(.*?)^\}", text, re.M | re.S)
    b = re.search(r"^\s*const BSS_BASE:\s*u16\s*=\s*(0x[0-9A-Fa-f]+)", blk.group(1) if blk else "", re.M)
    if not b:
        print(f"check_sram: no BSS_BASE for {target} in {mem}", file=sys.stderr)
        return 1
    kstate = int(b.group(1), 16)
    end = SRAM_START[target] + int(m.group(1))
    if end > kstate:
        print(f"check_sram: {target} statics end at 0x{end:04X}, past kernel state at "
              f"0x{kstate:04X}", file=sys.stderr)
        return 1
    print(f"statics 0x{SRAM_START[target]:04X}..0x{end - 1:04X}, "
          f"{kstate - end} B below kernel state ({target})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
