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
# Built-in driver `pwm` (class out): one PWM output, 8-bit fast PWM at clk/64
# (488 Hz at 8 MHz). n1 selects the channel and its pin:
#
#   0  OC1A  PD5 (328P: PB1)     Timer1
#   1  OC1B  PD4 (328P: PB2)     Timer1
#   2  OC2   PD7 (328P: OC2A PB3) Timer2
#
#   wr v     duty v (0..255): 0 holds the pin low, 255 high; otherwise the pin
#            is high (v + 1) / 256 of each period
#   rd       the duty last written
#
# The two Timer1 channels can run together; `cnt` needs Timer1 whole. The
# duty is kept in the device's private data (byte 0).

? target == atmega32 {
    const %T1A_R:  u8 = 0x4F     # TCCR1A
    const %T1B_R:  u8 = 0x4E     # TCCR1B
    const %O1AH_R: u8 = 0x4B     # OCR1AH
    const %O1AL_R: u8 = 0x4A
    const %O1BH_R: u8 = 0x49
    const %O1BL_R: u8 = 0x48
    const %T2A_R:  u8 = 0x45     # TCCR2 (WGM and COM)
    const %T2B_R:  u8 = 0x45     # TCCR2 (CS)
    const %O2_R:   u8 = 0x43     # OCR2
    const T2_WGM:  u8 = 0x48     # WGM20 | WGM21
    const T2_COM:  u8 = 0x20     # COM21
    const T2_CS:   u8 = 0x04     # clk/64 (Timer2 prescaler table)
    const PWM_PIN0: u8 = 29      # PD5
    const PWM_PIN1: u8 = 28      # PD4
    const PWM_PIN2: u8 = 31      # PD7
}
? target == atmega328p {
    const %T1A_R:  u8 = 0x80
    const %T1B_R:  u8 = 0x81
    const %O1AH_R: u8 = 0x89
    const %O1AL_R: u8 = 0x88
    const %O1BH_R: u8 = 0x8B
    const %O1BL_R: u8 = 0x8A
    const %T2A_R:  u8 = 0xB0     # TCCR2A
    const %T2B_R:  u8 = 0xB1     # TCCR2B
    const %O2_R:   u8 = 0xB3     # OCR2A
    const T2_WGM:  u8 = 0x03     # WGM21 | WGM20 (TCCR2A)
    const T2_COM:  u8 = 0x80     # COM2A1
    const T2_CS:   u8 = 0x04     # clk/64
    const PWM_PIN0: u8 = 9       # PB1
    const PWM_PIN1: u8 = 10      # PB2
    const PWM_PIN2: u8 = 11      # PB3
}

@pwm_pin($ch: u8) -> u8 {
    switch $ch {
        0 -> { return PWM_PIN0 }
        1 -> { return PWM_PIN1 }
    }
    return PWM_PIN2
}

# Duty $v on channel $ch: OCR = $v with the compare output connected, or the
# output disconnected and the pin driven low for 0.
@_pwm_apply($ch: u8, $v: u8) {
    ram mut $com: u8 = 0x80                    # COM1A1
    ? $ch == 1 { 0x20 -> $com }                # COM1B1
    ? $ch == 2 { T2_COM -> $com }
    ? $v == 0 { @pin_write(@pwm_pin($ch), 0) }
    switch $ch {
        0 -> {
            0 -> %O1AH_R
            $v -> %O1AL_R
        }
        1 -> {
            0 -> %O1BH_R
            $v -> %O1BL_R
        }
        * -> { $v -> %O2_R }
    }
    ? $ch == 2 {
        ? $v == 0 { %T2A_R & ~$com -> %T2A_R } : { %T2A_R | $com -> %T2A_R }
    } : {
        ? $v == 0 { %T1A_R & ~$com -> %T1A_R } : { %T1A_R | $com -> %T1A_R }
    }
}

@pwm_op($d: u8, $op: u8, $a: u16) -> u16 {
    ram imut $ch: u8 = $dev_addr[$d]
    ram imut $di: u16 = $d * DEV_DATA
    switch $op {
        DOP_INIT -> {
            ? $ch == 2 {
                %T2A_R | T2_WGM -> %T2A_R
                %T2B_R | T2_CS -> %T2B_R
            } : {
                (%T1A_R & 0xF0) | 0x01 -> %T1A_R   # WGM10: fast PWM 8-bit
                0x0B -> %T1B_R                     # WGM12 | CS11 | CS10 (clk/64)
            }
            0 -> $dev_data[$di]
            @_pwm_apply($ch, 0)
            return 0
        }
        DOP_WR -> {
            ? $a > 255 { @dev_fail(E_ARG) return 0 }
            $a & 0xFF -> $dev_data[$di]
            @_pwm_apply($ch, $a & 0xFF)
            return 0
        }
        DOP_RD -> { return @dev_result($dev_data[$di]) }
    }
    @dev_fail(E_NOOP)
    return 0
}

# sys pwm from an extension driver: duty $v on channel $ch, if a pwm device
# serves it. Returns 1 when done.
@pwm_set($ch: u16, $v: u16) -> u8 {
    ? $v > 255 { return 0 }
    loop 0..DEV_MAX -> $d {
        ? $dev_drv[$d] == D_PWM {
            ? $dev_addr[$d] == $ch {
                ? ($dev_flags[$d] & DF_OFF) == 0 {
                    $v & 0xFF -> $dev_data[$d * DEV_DATA]
                    @_pwm_apply($ch & 0xFF, $v & 0xFF)
                    return 1
                }
            }
        }
    }
    return 0
}
