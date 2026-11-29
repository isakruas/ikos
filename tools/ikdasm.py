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
"""Assembler for ikOS loadable drivers (IKD images).

Reads a driver source (.s), writes the binary image (.ikd) and a shell install
script (.sh) made of `hex` commands that rebuild the image byte for byte on the
target, e.g. on the external EEPROM volume:

    tools/ikdasm.py drivers/ikd/lm75.s                # -> lm75.ikd, lm75.sh
    tools/ikdasm.py drivers/ikd/lm75.s --dir ext/drv  # install path prefix
    tools/ikdasm.py --check drivers/ikd/*.s           # verify outputs are current
    tools/ikdasm.py --sync tests/09_drivers.rhai ...  # refresh embedded install lines

The instruction set, header layout and syscall numbers mirror kernel/driver.ik.

Source syntax (one statement per line, ';' or '#' starts a comment):

    .data 2                 data bytes the driver uses (0..8)
    .class out              device class: chr bus pin blk val (default) out
    .signed                 rd/ctl results are signed
    .op rd read             entry point of op init|rd|wr|ctl at label `read`
    .equ ADDR 0x48          named constant
    .byte 0x3F, 0x06, ...   bytes in the code (tables for `ldc`)
    read:                   label (code offset)
        lit ADDR*2+1        mnemonic with an expression operand
        sys tx              syscalls by name or number
        jz fail
"""

import argparse
import os
import re
import sys

MAGIC = b"IKD"
VERSION = 1
HDR = 12
CODE_MAX = 128
DATA_MAX = 8
LINE_MAX = 62           # shell input line limit (shell/shell.ik)

OPS = {"init": 0, "rd": 1, "wr": 2, "ctl": 3}

# mnemonic -> (opcode, operand kind): None, "u8", "u16", "data", "label", "sys"
INSNS = {
    "end":   (0x00, None),
    "lit":   (0x01, "u8"),
    "lit16": (0x02, "u16"),
    "arga":  (0x03, None),
    "argb":  (0x04, None),
    "ld":    (0x05, "data"),
    "st":    (0x06, "data"),
    "dup":   (0x07, None),
    "drop":  (0x08, None),
    "swap":  (0x09, None),
    "over":  (0x0A, None),
    "add":   (0x10, None),
    "sub":   (0x11, None),
    "mul":   (0x12, None),
    "div":   (0x13, None),
    "mod":   (0x14, None),
    "and":   (0x15, None),
    "or":    (0x16, None),
    "xor":   (0x17, None),
    "shl":   (0x18, None),
    "shr":   (0x19, None),
    "not":   (0x1A, None),
    "eq":    (0x1B, None),
    "lt":    (0x1C, None),
    "gt":    (0x1D, None),
    "sex":   (0x1E, None),
    "jmp":   (0x20, "label"),
    "jz":    (0x21, "label"),
    "jnz":   (0x22, "label"),
    "call":  (0x23, "label"),
    "ret":   (0x24, None),
    "ldc":   (0x25, "label"),
    "sys":   (0x30, "sys"),
}

SYSCALLS = {
    "start": 0, "stop": 1, "tx": 2, "rxa": 3, "rxn": 4, "spi": 5,
    "pin": 6, "setp": 7, "sleep": 8, "putc": 9, "putu": 10, "putx": 11,
    "puti": 12, "adc": 13, "ticks": 14, "fail": 15, "mode": 16,
    "addr": 17, "par": 18, "claim": 19, "pwm": 20, "badarg": 21,
}

# Device classes (kernel/dev.ik C_*), stored in header flags bits 4..6.
CLASSES = {"chr": 1, "bus": 2, "pin": 3, "blk": 4, "val": 5, "out": 6}

SIZES = {None: 1, "u8": 2, "u16": 3, "data": 2, "label": 2, "sys": 2}


class AsmError(Exception):
    pass


def crc8(data):
    """std/crc @crc8: reflected polynomial 0x8C, initial value 0."""
    crc = 0
    for b in data:
        crc ^= b
        for _ in range(8):
            odd = crc & 1
            crc >>= 1
            if odd:
                crc ^= 0x8C
    return crc


def evaluate(expr, symbols, where):
    """Evaluate an operand expression: integers, 'c' characters, symbols and
    + - * / & | ( ). Nothing else is accepted."""
    def char(m):
        return str(ord(m.group(1)))
    text = re.sub(r"'(.)'", char, expr)
    tokens = re.findall(r"0x[0-9A-Fa-f]+|\d+|[A-Za-z_][A-Za-z0-9_]*|[-+*/&|()]|\S", text)
    out = []
    for t in tokens:
        if re.fullmatch(r"0x[0-9A-Fa-f]+|\d+", t):
            out.append(str(int(t, 0)))
        elif re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", t):
            if t not in symbols:
                raise AsmError(f"{where}: unknown symbol '{t}'")
            out.append(str(symbols[t]))
        elif t in "+-*/&|()":
            out.append("//" if t == "/" else t)
        else:
            raise AsmError(f"{where}: unexpected '{t}' in expression")
    try:
        return int(eval(" ".join(out), {"__builtins__": {}}, {}))
    except Exception as e:  # syntax errors in the expression
        raise AsmError(f"{where}: bad expression '{expr}' ({e})")


def parse(src, path):
    """Return a list of (lineno, kind, fields) statements."""
    stmts = []
    for n, raw in enumerate(src.splitlines(), 1):
        line = re.split(r"[;#]", raw, maxsplit=1)[0].strip()
        while True:
            m = re.match(r"([A-Za-z_][A-Za-z0-9_]*):\s*(.*)", line)
            if not m:
                break
            stmts.append((n, "label", [m.group(1)]))
            line = m.group(2)
        if line:
            parts = line.split(None, 1)
            head = parts[0].lower()
            rest = parts[1].strip() if len(parts) > 1 else ""
            stmts.append((n, head, rest))
    return stmts


def assemble(src, path):
    stmts = parse(src, path)
    symbols = {}
    labels = {}
    entries = {}
    data_len = 0

    # Pass 1: constants, sizes and label offsets.
    pc = 0
    for n, head, rest in stmts:
        where = f"{path}:{n}"
        if head == "label":
            name = rest[0]
            if name in labels or name in symbols:
                raise AsmError(f"{where}: '{name}' defined twice")
            labels[name] = pc
        elif head == ".equ":
            parts = rest.split(None, 1)
            if len(parts) != 2:
                raise AsmError(f"{where}: .equ NAME VALUE")
            if parts[0] in symbols or parts[0] in labels:
                raise AsmError(f"{where}: '{parts[0]}' defined twice")
            symbols[parts[0]] = evaluate(parts[1], symbols, where)
        elif head in (".op", ".data", ".signed", ".class"):
            pass
        elif head == ".byte":
            pc += len([x for x in rest.split(",") if x.strip()])
        elif head in INSNS:
            pc += SIZES[INSNS[head][1]]
        else:
            raise AsmError(f"{where}: unknown statement '{head}'")

    # Pass 2: directives and code.
    code = bytearray()
    flags = 0
    for n, head, rest in stmts:
        where = f"{path}:{n}"
        if head in ("label", ".equ"):
            continue
        if head == ".data":
            data_len = evaluate(rest, symbols, where)
            if not 0 <= data_len <= DATA_MAX:
                raise AsmError(f"{where}: .data must be 0..{DATA_MAX}")
            continue
        if head == ".signed":
            flags |= 1
            continue
        if head == ".class":
            if rest not in CLASSES:
                raise AsmError(f"{where}: .class {'|'.join(CLASSES)}")
            flags = (flags & 0x0F) | (CLASSES[rest] << 4)
            continue
        if head == ".byte":
            for x in rest.split(","):
                if x.strip():
                    v = evaluate(x.strip(), symbols, where)
                    if not 0 <= v < 0x100:
                        raise AsmError(f"{where}: {v} does not fit 8 bits")
                    code.append(v)
            continue
        if head == ".op":
            parts = rest.split()
            if len(parts) != 2 or parts[0] not in OPS:
                raise AsmError(f"{where}: .op init|rd|wr|ctl LABEL")
            if parts[1] not in labels:
                raise AsmError(f"{where}: unknown label '{parts[1]}'")
            if parts[0] in entries:
                raise AsmError(f"{where}: op '{parts[0]}' given twice")
            entries[parts[0]] = labels[parts[1]]
            continue
        op, kind = INSNS[head]
        code.append(op)
        if kind is None:
            if rest:
                raise AsmError(f"{where}: '{head}' takes no operand")
            continue
        if not rest:
            raise AsmError(f"{where}: '{head}' needs an operand")
        if kind == "label":
            if rest not in labels:
                raise AsmError(f"{where}: unknown label '{rest}'")
            code.append(labels[rest])
        elif kind == "sys":
            num = SYSCALLS.get(rest.lower())
            if num is None:
                num = evaluate(rest, symbols, where)
            if num not in SYSCALLS.values():
                raise AsmError(f"{where}: unknown syscall '{rest}'")
            code.append(num)
        else:
            v = evaluate(rest, symbols, where)
            if kind == "u16":
                if not -0x8000 <= v <= 0xFFFF:
                    raise AsmError(f"{where}: {v} does not fit 16 bits")
                v &= 0xFFFF
                code += bytes((v & 0xFF, v >> 8))
            else:
                if kind == "data" and not 0 <= v < data_len:
                    raise AsmError(f"{where}: data index {v} outside .data {data_len}")
                if kind == "u8" and not 0 <= v < 0x100:
                    raise AsmError(f"{where}: {v} does not fit 8 bits (use lit16)")
                code.append(v)

    if not code:
        raise AsmError(f"{path}: no code")
    if len(code) > CODE_MAX:
        raise AsmError(f"{path}: {len(code)} code bytes, limit is {CODE_MAX}")
    if not entries:
        raise AsmError(f"{path}: no .op entry point")
    for name, off in entries.items():
        if off >= len(code):
            raise AsmError(f"{path}: op '{name}' points past the end of the code")
    for name, off in labels.items():
        if off > 0xFF:
            raise AsmError(f"{path}: label '{name}' beyond offset 255")

    hdr = bytearray(MAGIC)
    hdr.append(VERSION)
    hdr.append(len(code))
    hdr.append(crc8(code))
    for name in ("init", "rd", "wr", "ctl"):
        hdr.append(entries.get(name, 0xFF))
    hdr.append(data_len)
    hdr.append(flags)
    assert len(hdr) == HDR
    return bytes(hdr + code)


def install_script(image, target):
    """Shell lines that append `image` to `target` with the `hex` command."""
    prefix = f"hex {target} "
    room = (LINE_MAX - len(prefix)) // 2
    if room < 1:
        raise AsmError(f"install path '{target}' leaves no room on a {LINE_MAX}-char line")
    lines = []
    for i in range(0, len(image), room):
        lines.append(prefix + image[i:i + room].hex().upper())
    return "\n".join(lines) + "\n"


def outputs(src_path, directory):
    name = os.path.splitext(os.path.basename(src_path))[0]
    if not re.fullmatch(r"[a-z0-9_]{1,8}", name):
        raise AsmError(f"{src_path}: driver file names are 1..8 chars of [a-z0-9_]")
    with open(src_path) as f:
        image = assemble(f.read(), src_path)
    base = os.path.splitext(src_path)[0]
    return {
        base + ".ikd": image,
        base + ".sh": install_script(image, f"{directory}/{name}").encode(),
    }


SYNC_RE = re.compile(r"(// ikdasm:begin (\S+)\n)(.*?)(// ikdasm:end)", re.S)


def sync_text(text, produced):
    """Regenerate every block between `// ikdasm:begin <script.sh>` and
    `// ikdasm:end` as a Rhai array of the script's lines, named after the
    driver in upper case. Scripts assembled in this run take precedence over
    the files on disk."""
    def block(m):
        sh = m.group(2)
        if sh in produced:
            lines = produced[sh].decode().splitlines()
        elif os.path.exists(sh):
            with open(sh) as f:
                lines = f.read().splitlines()
        else:
            raise AsmError(f"{sh} does not exist (referenced by an ikdasm block)")
        name = os.path.splitext(os.path.basename(sh))[0].upper()
        body = f"let {name} = [\n" + "".join(f'    "{l}",\n' for l in lines) + "];\n"
        return m.group(1) + body + m.group(4)
    return SYNC_RE.sub(block, text)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("sources", nargs="+", help="driver sources (.s)")
    ap.add_argument("--dir", default="drv",
                    help="directory the install script writes to (default: drv, relative to the shell's cwd)")
    ap.add_argument("--check", action="store_true",
                    help="fail if an output (or a --sync file) is missing or out of date")
    ap.add_argument("--sync", action="append", default=[], metavar="FILE",
                    help="refresh the ikdasm:begin/end blocks of FILE from the install scripts")
    args = ap.parse_args(argv)
    stale = []
    try:
        produced = {}
        for src in args.sources:
            produced.update(outputs(src, args.dir))
        targets = list(produced.items())
        for path in args.sync:
            with open(path) as f:
                targets.append((path, sync_text(f.read(), produced).encode()))
        for path, data in targets:
            current = None
            if os.path.exists(path):
                with open(path, "rb") as f:
                    current = f.read()
            if current == data:
                continue
            if args.check:
                stale.append(path)
            else:
                with open(path, "wb") as f:
                    f.write(data)
                print(f"wrote {path} ({len(data)} bytes)")
    except AsmError as e:
        print(f"ikdasm: {e}", file=sys.stderr)
        return 1
    for p in stale:
        print(f"ikdasm: {p} is out of date; run `make drivers`", file=sys.stderr)
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())
