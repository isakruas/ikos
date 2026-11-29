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
# Built-in driver `gpio` (class pin): the digital ports. A pin number is
# port * 8 + bit with port A = 0, B = 1, C = 2, D = 3 (PB3 = 11, PD7 = 31).
#
#   rd p       level of pin p (0 or 1)
#   wr p v     drive pin p low (v = 0) or high, making it an output
#   ctl 0 p    make pin p an input
#   ctl 1 p    make pin p an input with the pull-up on
#   ctl 2 p    make pin p an output
#   ctl 3 p    toggle output pin p
#
# Pins that another device holds (the USART, TWI and SPI pins, a PWM output)
# are refused with E_RES, as is a pin the part does not have (E_ARG).

ram mut $pin_res: u8[4] = 0    # pins held by built-in devices, one bit per pin
ram mut $pin_own: u8[16] = 0   # extension device holding each pin: device
                               # index + 1, or 0; 4 bits per pin

? target == atmega32 {
    const PIN_UART: u8 = 24      # PD0 RXD, PD1 TXD
    const PIN_I2C:  u8 = 16      # PC0 SCL, PC1 SDA
    const GP_A: u16 = 0x39       # PINA (DDRA = +1, PORTA = +2)
    const GP_B: u16 = 0x36
    const GP_C: u16 = 0x33
    const GP_D: u16 = 0x30
    const PIN_SS:   u8 = 12      # PB4 (PB4..PB7: SS MOSI MISO SCK)
    const PIN_MOSI: u8 = 13
    const PIN_SCK:  u8 = 15
}
? target == atmega328p {
    const PIN_UART: u8 = 24      # PD0 RXD, PD1 TXD
    const PIN_I2C:  u8 = 20      # PC4 SDA, PC5 SCL
    const GP_A: u16 = 0          # no port A
    const GP_B: u16 = 0x23
    const GP_C: u16 = 0x26
    const GP_D: u16 = 0x29
    const PIN_SS:   u8 = 10      # PB2 (PB2..PB5: SS MOSI MISO SCK)
    const PIN_MOSI: u8 = 11
    const PIN_SCK:  u8 = 13
}

# Address of the PIN register of $port (DDR = +1, PORT = +2), or 0 if the part
# has no such port.
@_gpio_base($port: u8) -> u16 {
    switch $port {
        0 -> { return GP_A }
        1 -> { return GP_B }
        2 -> { return GP_C }
        3 -> { return GP_D }
    }
    return 0
}

@_bit($n: u8) -> u8 {
    ram mut $m: u8 = 1
    loop 0..($n & 7) -> $i { $m * 2 -> $m }
    return $m
}

# Reserve $n consecutive pins from $pin for a device. Returns 0 if one of them
# is already reserved.
@pin_claim($pin: u8, $n: u8) -> u8 {
    loop 0..$n -> $k {
        ram imut $p: u8 = $pin + $k
        ? ($pin_res[$p / 8] & @_bit($p)) != 0 { return 0 }
        ? @pin_owner($p) != 0 { return 0 }
    }
    loop 0..$n -> $k {
        ram imut $p2: u8 = $pin + $k
        $pin_res[$p2 / 8] | @_bit($p2) -> $pin_res[$p2 / 8]
    }
    return 1
}
@pin_free($pin: u8, $n: u8) {
    loop 0..$n -> $k {
        ram imut $p: u8 = $pin + $k
        $pin_res[$p / 8] & ~@_bit($p) -> $pin_res[$p / 8]
    }
}

# Check that $pin exists and is free; returns 0 (ok), E_ARG or E_RES.
@pin_check($pin: u8) -> u8 {
    ? $pin >= 32 { return E_ARG }
    ? @_gpio_base($pin / 8) == 0 { return E_ARG }
    ? ($pin_res[$pin / 8] & @_bit($pin)) != 0 { return E_RES }
    ? @pin_owner($pin) != 0 { return E_RES }
    return 0
}

# The extension device holding $pin, plus 1, or 0.
@pin_owner($pin: u8) -> u8 {
    ram imut $v: u8 = $pin_own[$pin / 2]
    ? ($pin & 1) == 1 { return $v / 16 }
    return $v & 0x0F
}

@_pin_own_set($pin: u8, $o: u8) {
    ram imut $v: u8 = $pin_own[$pin / 2]
    ? ($pin & 1) == 1 {
        ($v & 0x0F) | ($o * 16) -> $pin_own[$pin / 2]
        return
    }
    ($v & 0xF0) | $o -> $pin_own[$pin / 2]
}

# Extension device $d takes pin $pin for itself (again, if it already holds
# it). Returns 0 if a built-in or another extension device holds it.
@pin_ext_claim($pin: u8, $d: u8) -> u8 {
    ? ($pin_res[$pin / 8] & @_bit($pin)) != 0 { return 0 }
    ram imut $o: u8 = @pin_owner($pin)
    ? $o == $d + 1 { return 1 }
    ? $o != 0 { return 0 }
    @_pin_own_set($pin, $d + 1)
    return 1
}

# Release every pin extension device $d holds (removed, or its init failed).
@pin_ext_free($d: u8) {
    loop 0..32 -> $p {
        ? @pin_owner($p) == $d + 1 { @_pin_own_set($p, 0) }
    }
}

# Device slots $x and $y were exchanged: so are the pins they hold.
@pin_ext_swap($x: u8, $y: u8) {
    loop 0..32 -> $p {
        ram imut $o: u8 = @pin_owner($p)
        ? $o == $x + 1 { @_pin_own_set($p, $y + 1) } : {
            ? $o == $y + 1 { @_pin_own_set($p, $x + 1) }
        }
    }
}

# Raw pin access for drivers that own the pin (no reservation check).
@pin_mode($pin: u8, $mode: u8) {
    ram imut $base: u16 = @_gpio_base($pin / 8)
    ram ptr u8 $ddr = $base + 1
    ram ptr u8 $port = $base + 2
    ram imut $m: u8 = @_bit($pin)
    ? $mode == 2 {
        *$ddr | $m -> *$ddr
        return
    }
    *$ddr & ~$m -> *$ddr
    ? $mode == 1 { *$port | $m -> *$port } : { *$port & ~$m -> *$port }
}
@pin_write($pin: u8, $v: u8) {
    ram imut $base: u16 = @_gpio_base($pin / 8)
    ram ptr u8 $port = $base + 2
    ram imut $m: u8 = @_bit($pin)
    ? $v != 0 { *$port | $m -> *$port } : { *$port & ~$m -> *$port }
    @pin_mode($pin, 2)
}
@pin_read($pin: u8) -> u8 {
    ram imut $base: u16 = @_gpio_base($pin / 8)
    ram ptr u8 $in = $base
    ? (*$in & @_bit($pin)) != 0 { return 1 }
    return 0
}

@gpio_op($op: u8, $a: u16, $b: u16) -> u16 {
    ? $op == DOP_INIT { return 0 }
    ram mut $pin: u8 = $a & 0xFF
    ? $op == DOP_CTL { $b & 0xFF -> $pin }
    ram mut $e: u8 = E_ARG
    ? $a < 256 { ? $b < 256 { @pin_check($pin) -> $e } }
    ? $e != 0 { @dev_fail($e) return 0 }
    switch $op {
        DOP_RD -> { return @dev_result(@pin_read($pin)) }
        DOP_WR -> { @pin_write($pin, $b & 0xFF) }
        DOP_CTL -> {
            ? $a < 3 { @pin_mode($pin, $a & 0xFF) return 0 }
            ? $a == 3 {
                ram ptr u8 $port = @_gpio_base($pin / 8) + 2
                ram mut $v: u8 = 1
                ? (*$port & @_bit($pin)) != 0 { 0 -> $v }
                @pin_write($pin, $v)
                return 0
            }
            @dev_fail(E_NOOP)
        }
    }
    return 0
}
