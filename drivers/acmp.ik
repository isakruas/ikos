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
# Built-in driver `acmp` (class val): the analog comparator, AIN0 (PB2; 328P:
# PD6) against AIN1 (PB3; 328P: PD7). n1 selects the edges it counts:
# 0 both, 2 falling, 3 rising (of the output, AIN0 > AIN1).
#
#   rd       the output: 1 while AIN0 > AIN1
#   ctl 0    the edges counted since the last ctl 0 (16 bits), and clear

? target == atmega32 {
    const %ACSR_R: u8 = 0x28
    isr ANA_COMP { $acmp_n + 1 -> $acmp_n }
    const ACMP_PIN: u8 = 10      # PB2, PB3
}
? target == atmega328p {
    const %ACSR_R: u8 = 0x50
    isr ANALOG_COMP { $acmp_n + 1 -> $acmp_n }
    const ACMP_PIN: u8 = 30      # PD6, PD7
}

ram mut $acmp_n: u16 = 0

@acmp_op($d: u8, $op: u8) -> u16 {
    switch $op {
        DOP_INIT -> {
            ram imut $m: u8 = $dev_addr[$d]
            ? $m == 1 { @dev_fail(E_ARG) return 0 }
            ? $m > 3 { @dev_fail(E_ARG) return 0 }
            @pin_mode(ACMP_PIN, 0)
            @pin_mode(ACMP_PIN + 1, 0)
            $m -> %ACSR_R                   # ACIS, interrupt off
            0x10 | $m -> %ACSR_R            # clear ACI
            0 -> $acmp_n
            0x08 | $m -> %ACSR_R            # ACIE
            return 0
        }
        DOP_RD -> { return @dev_result((%ACSR_R / 32) & 1) }
        DOP_CTL -> {
            ram imut $s: u8 = @irq_disable()
            ram imut $n: u16 = $acmp_n
            0 -> $acmp_n
            @irq_restore($s)
            return @dev_result($n)
        }
    }
    @dev_fail(E_NOOP)
    return 0
}

@acmp_stop() {
    0x80 -> %ACSR_R                         # ACD: comparator off
}
