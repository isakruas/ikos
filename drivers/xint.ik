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
# Built-in driver `xint` (class val): an external interrupt line counting
# edges. n1 selects the line, n2 the edges (default 2):
#
#   line 0  INT0  PD2          edges 1 any change, 2 falling, 3 rising
#   line 1  INT1  PD3
#   line 2  INT2  PB2 (ATmega32 only; edges 2 or 3)
#
# The pin becomes an input with its pull-up on.
#
#   rd       edges counted (16 bits, wraps)
#   ctl 0    the count, and clear it
#   ctl 1 t  wait up to t ticks (0: 65535) for the next edge; the count, or
#            E_BUS if none came

? target == atmega32 {
    const %XCR_R:  u8 = 0x55     # MCUCR: ISC11 ISC10 ISC01 ISC00
    const %XCR2_R: u8 = 0x54     # MCUCSR: ISC2 (bit 6)
    const %XMSK_R: u8 = 0x5B     # GICR: INT1 7, INT0 6, INT2 5
    const %XFLG_R: u8 = 0x5A     # GIFR
    const XINT_LINES: u8 = 3
    const XINT_B0: u8 = 0x40
    const XINT_B1: u8 = 0x80
    const XINT_B2: u8 = 0x20
    isr INT0 { $xint_n[0] + 1 -> $xint_n[0] }
    isr INT1 { $xint_n[1] + 1 -> $xint_n[1] }
    isr INT2 { $xint_n[2] + 1 -> $xint_n[2] }
}
? target == atmega328p {
    const %XCR_R:  u8 = 0x69     # EICRA
    const %XCR2_R: u8 = 0x69
    const %XMSK_R: u8 = 0x3D     # EIMSK: INT1 1, INT0 0
    const %XFLG_R: u8 = 0x3C     # EIFR
    const XINT_LINES: u8 = 2
    const XINT_B0: u8 = 0x01
    const XINT_B1: u8 = 0x02
    const XINT_B2: u8 = 0x00
    isr INT0 { $xint_n[0] + 1 -> $xint_n[0] }
    isr INT1 { $xint_n[1] + 1 -> $xint_n[1] }
}

ram mut $xint_n: u16[3] = 0

@xint_pin($line: u8) -> u8 {
    switch $line {
        0 -> { return 26 }       # PD2
        1 -> { return 27 }       # PD3
    }
    return 10                    # PB2
}

# GICR/EIMSK (and GIFR/EIFR) bit of $line.
@_xint_bit($line: u8) -> u8 {
    switch $line {
        0 -> { return XINT_B0 }
        1 -> { return XINT_B1 }
    }
    return XINT_B2
}

@_xint_count($line: u8) -> u16 {
    ram imut $s: u8 = @irq_disable()
    ram imut $n: u16 = $xint_n[$line]
    @irq_restore($s)
    return $n
}

@xint_op($d: u8, $op: u8, $a: u16, $b: u16) -> u16 {
    ram imut $line: u8 = $dev_addr[$d]
    switch $op {
        DOP_INIT -> {
            ram mut $e: u16 = $dev_par[$d]
            ? $e == 0 { 2 -> $e }
            ? $line >= XINT_LINES { @dev_fail(E_ARG) return 0 }
            ? $e > 3 { @dev_fail(E_ARG) return 0 }
            ? $line == 2 { ? $e < 2 { @dev_fail(E_ARG) return 0 } }
            ram imut $m: u8 = @_xint_bit($line)
            %XMSK_R & ~$m -> %XMSK_R
            @pin_mode(@xint_pin($line), 1)
            ? $line == 2 {
                ? $e == 3 { %XCR2_R | 0x40 -> %XCR2_R } : { %XCR2_R & 0xBF -> %XCR2_R }
            } : {
                ram imut $sh: u8 = $line * 2
                ram mut $mask: u8 = 3
                ram mut $val: u8 = $e & 3
                loop 0..$sh -> $k {
                    $mask * 2 -> $mask
                    $val * 2 -> $val
                }
                (%XCR_R & ~$mask) | $val -> %XCR_R
            }
            $m -> %XFLG_R                       # clear a pending edge
            0 -> $xint_n[$line]
            %XMSK_R | $m -> %XMSK_R
            return 0
        }
        DOP_RD -> { return @dev_result(@_xint_count($line)) }
        DOP_CTL -> {
            ? $a == 0 {
                ram imut $s: u8 = @irq_disable()
                ram imut $n: u16 = $xint_n[$line]
                0 -> $xint_n[$line]
                @irq_restore($s)
                return @dev_result($n)
            }
            ? $a == 1 { return @_xint_wait($line, $b) }
        }
    }
    @dev_fail(E_NOOP)
    return 0
}

# Wait for the count of $line to change, yielding, for up to $t ticks.
@_xint_wait($line: u8, $t: u16) -> u16 {
    ram mut $left: u16 = $t
    ? $left == 0 { 0xFFFF -> $left }
    ram imut $n0: u16 = @_xint_count($line)
    ram mut $last: u16 = @uptime()
    loop * {
        ram imut $n: u16 = @_xint_count($line)
        ? $n != $n0 { return @dev_result($n) }
        ? $left == 0 {
            @dev_fail(E_BUS)
            return 0
        }
        ram imut $now: u16 = @uptime()
        ? $now != $last {
            $left - 1 -> $left
            $now -> $last
        }
        @sys_yield()
    }
    return 0
}

@xint_stop($line: u8) {
    %XMSK_R & ~@_xint_bit($line) -> %XMSK_R
}
