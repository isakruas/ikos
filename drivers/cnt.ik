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
# Built-in driver `cnt` (class val): Timer1 as a counter. n1 selects the mode:
#
#   0  counts rising edges on T1 (PB1; 328P: PD5)
#        rd       the count (16 bits, wraps)
#        ctl 0    clear it
#   1  measures the period between rising edges on ICP1 (PD6; 328P: PB0) with
#      Timer1 at clk/8 (1 us per count at 8 MHz) and input capture
#        rd       the last period in counts (0 = fewer than two edges yet)
#
# Takes Timer1 whole, so it excludes the pwm channels 0 and 1.

? target == atmega32 {
    const %C1A_R:  u8 = 0x4F     # TCCR1A
    const %C1B_R:  u8 = 0x4E     # TCCR1B
    const %C1L_R:  u8 = 0x4C     # TCNT1L
    const %C1H_R:  u8 = 0x4D
    const %ICL_R:  u8 = 0x46     # ICR1L
    const %ICH_R:  u8 = 0x47
    const %CMSK_R: u8 = 0x59     # TIMSK
    const %CFLG_R: u8 = 0x58     # TIFR
    const CNT_PIN_T:   u8 = 9    # PB1 (T1)
    const CNT_PIN_ICP: u8 = 30   # PD6 (ICP1)
    isr TIMER1_CAPT { @_cnt_capture() }
}
? target == atmega328p {
    const %C1A_R:  u8 = 0x80
    const %C1B_R:  u8 = 0x81
    const %C1L_R:  u8 = 0x84
    const %C1H_R:  u8 = 0x85
    const %ICL_R:  u8 = 0x86
    const %ICH_R:  u8 = 0x87
    const %CMSK_R: u8 = 0x6F     # TIMSK1
    const %CFLG_R: u8 = 0x36     # TIFR1
    const CNT_PIN_T:   u8 = 29   # PD5 (T1)
    const CNT_PIN_ICP: u8 = 8    # PB0 (ICP1)
    isr TIMER1_CAPT { @_cnt_capture() }
}
const CNT_ICF: u8 = 0x20         # ICF1 / ICIE1 (TICIE1): bit 5 on both parts

ram mut $cnt_last:   u16 = 0
ram mut $cnt_period: u16 = 0
ram mut $cnt_edges:  u8  = 0     # captures seen, saturating at 2

@_cnt_capture() {
    ram imut $lo: u16 = %ICL_R
    ram imut $hi: u16 = %ICH_R
    ram imut $now: u16 = $lo + ($hi * 256)
    ? $cnt_edges != 0 { $now - $cnt_last -> $cnt_period }
    ? $cnt_edges < 2 { $cnt_edges + 1 -> $cnt_edges }
    $now -> $cnt_last
}

@cnt_pin($mode: u16) -> u8 {
    ? $mode == 0 { return CNT_PIN_T }
    return CNT_PIN_ICP
}

@cnt_op($d: u8, $op: u8) -> u16 {
    ram imut $mode: u8 = $dev_addr[$d]
    switch $op {
        DOP_INIT -> {
            @pin_mode(@cnt_pin($mode), 0)
            0 -> %C1A_R
            %CMSK_R & ~CNT_ICF -> %CMSK_R
            0 -> %C1H_R
            0 -> %C1L_R
            ? $mode == 0 {
                0x07 -> %C1B_R                  # external clock T1, rising edge
            } : {
                0 -> $cnt_edges
                0 -> $cnt_period
                0x42 -> %C1B_R                  # ICES1 (rising) | CS11 (clk/8)
                CNT_ICF -> %CFLG_R              # clear a stale ICF1
                %CMSK_R | CNT_ICF -> %CMSK_R    # input capture interrupt
            }
            return 0
        }
        DOP_RD -> {
            ? $mode == 0 {
                ram imut $lo: u16 = %C1L_R
                ram imut $hi: u16 = %C1H_R
                return @dev_result($lo + ($hi * 256))
            }
            return @dev_result($cnt_period)
        }
        DOP_CTL -> {
            ? $mode == 0 {
                0 -> %C1H_R
                0 -> %C1L_R
                return 0
            }
        }
    }
    @dev_fail(E_NOOP)
    return 0
}

# Stop the timer when the device goes away (`dev rm`).
@cnt_stop() {
    0 -> %C1B_R
    %CMSK_R & ~CNT_ICF -> %CMSK_R
}
