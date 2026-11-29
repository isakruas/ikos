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
# UART console: byte and string output, decimal/hex formatting, line input.
# Wraps std/uart and std/conv.

# Single output chokepoint. When a command's output is redirected to a file
# (REDIRECT_MODE != 0) every byte is appended there instead of the UART, so any
# command's text can be captured without per-command changes. ikOS owns this
# routing here rather than in std/uart so the shared standard library stays generic.
@putc($c: u8) {
    ram ptr u8 $rm = REDIRECT_MODE
    ? *$rm != 0 {
        ram ptr u8 $rd = REDIRECT_DEV
        ram ptr u16 $rn = REDIRECT_NODE
        @fs_append_byte(*$rd, *$rn, $c)
        return
    }
    @uart_send($c)
}

@puts($s: str ram) {
    ram ptr u8 $p = $s
    ram mut $i: u16 = 0
    loop * {
        ram imut $c: u8 = *($p + $i)
        ? $c == 0 { return }
        @putc($c)
        $i + 1 -> $i
    }
}

@nl() { @putc(10) }

# Fixed console messages, kept in flash (not SRAM). @putm prints one by id.
const MSG_BANNER: u8 = 0
const MSG_CLS: u8 = 1
const MSG_PROMPT: u8 = 2
const MSG_T: u8 = 3
const MSG_SP4: u8 = 4
const MSG_BAR: u8 = 5
const MSG_LAST: u8 = 6
const MSG_MID: u8 = 7
const MSG_MORE: u8 = 8
const MSG_IO: u8 = 9
const MSG_STK: u8 = 10
const MSG_0X: u8 = 11
const MSG_OK: u8 = 12

@putm($id: u8) {
    flash str $T = "\nikOS 0.1.0 Sauva GPL-3.0+\n\x00\x1b[2J\x1b[H\x00$ \x00T: \x00    \x00|   \x00`-- \x00|-- \x00 ...\x00!io \x00\n!stk \x000x\x00ok\n\x00"
    ram mut $pos: u16 = 0
    ram mut $n: u8 = 0
    loop 0..512 -> $k {
        ram imut $c: u8 = $T[$pos]
        ? $n == $id {
            ? $c == 0 { return }
            @putc($c)
        } : {
            ? $c == 0 { $n + 1 -> $n }
        }
        $pos + 1 -> $pos
    }
}


@kbanner() {
    @putm(MSG_BANNER)
}

# Terse error reply (shared so command text stays out of SRAM).
@eperr() { @putc(63) @putc(10) }

@put_u16($v: u16) {
    ram mut $b: u8[8] = 0
    @utoa($v, &$b[0])
    @puts(&$b[0])
}

@put_hex($v: u16) {
    ram mut $b: u8[8] = 0
    @utoa_hex($v, &$b[0])
    @puts(&$b[0])
}

# Non-blocking input: returns 1 and writes *$dst if a byte is waiting, else 0.
@getc_ready($dst: ptr ram u8) -> u8 {
    ? @uart_available() == 1 {
        @uart_receive() -> *$dst
        return 1
    }
    return 0
}
