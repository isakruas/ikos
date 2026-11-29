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
# Dispatch of the pin-class and remaining bus built-ins (see @dev_op).
@dev_op2($d: u8, $op: u8, $a: u16, $b: u16) -> u16 {
    switch $dev_drv[$d] {
        D_GPIO -> { return @gpio_op($op, $a, $b) }
        D_ADC  -> { return @adc_op($op, $a) }
        D_SPI  -> { return @spi_op($op, $a, $dev_par[$d]) }
        D_PWM  -> { return @pwm_op($d, $op, $a) }
        D_CNT  -> { return @cnt_op($d, $op) }
        D_ACMP -> { return @acmp_op($d, $op) }
        D_XINT -> { return @xint_op($d, $op, $a, $b) }
    }
    @dev_fail(E_NOOP)
    return 0
}

# Peripherals a built-in device claims (R_*), and its pins.
const R_USART: u16 = 0x0001
const R_TWI:   u16 = 0x0002
const R_SPI:   u16 = 0x0004
const R_ADC:   u16 = 0x0008
const R_EE:    u16 = 0x0010
const R_GPIO:  u16 = 0x0020
const R_T1A:   u16 = 0x0040    # Timer1 compare unit A (pwm 0)
const R_T1B:   u16 = 0x0080    # Timer1 compare unit B (pwm 1)
const R_T2:    u16 = 0x0100    # Timer2 (pwm 2)
const R_ACMP:  u16 = 0x0200
const R_INT0:  u16 = 0x0400    # INT1 = 0x0800, INT2 = 0x1000

@_res_of($d: u8) -> u16 {
    ram imut $n: u8 = $dev_addr[$d]
    switch $dev_drv[$d] {
        D_UART -> { return R_USART }
        D_I2C  -> { return R_TWI }
        D_SPI  -> { return R_SPI }
        D_ADC  -> { return R_ADC }
        D_EE   -> { return R_EE }
        D_GPIO -> { return R_GPIO }
        D_PWM  -> {
            ? $n == 0 { return R_T1A }
            ? $n == 1 { return R_T1B }
            return R_T2
        }
        D_CNT  -> { return R_T1A | R_T1B }
        D_ACMP -> { return R_ACMP }
        D_XINT -> {
            ram mut $r: u16 = R_INT0
            loop 0..($n & 3) -> $k { $r * 2 -> $r }
            return $r
        }
    }
    return 0
}

# First pin and pin count of built-in device $d (count 0: none).
ram mut $res_pins: u8 = 0
@_pins_of($d: u8) -> u8 {
    ram imut $n: u8 = $dev_addr[$d]
    1 -> $res_pins
    switch $dev_drv[$d] {
        D_UART -> {
            2 -> $res_pins
            return PIN_UART
        }
        D_I2C  -> {
            2 -> $res_pins
            return PIN_I2C
        }
        D_SPI  -> {
            4 -> $res_pins
            return PIN_SS
        }
        D_PWM  -> { return @pwm_pin($n) }
        D_CNT  -> { return @cnt_pin($n) }
        D_ACMP -> {
            2 -> $res_pins
            return ACMP_PIN
        }
        D_XINT -> { return @xint_pin($n) }
    }
    0 -> $res_pins
    return 0
}

# Claim the peripheral and pins of built-in device $d. Returns 0 or E_RES
# (or E_ARG for a channel, mode or line the part does not have).
@dev_claim($d: u8) -> u8 {
    ram imut $id: u8 = $dev_drv[$d]
    ram imut $n: u8 = $dev_addr[$d]
    ? $id == D_PWM { ? $n > 2 { return E_ARG } }
    ? $id == D_CNT { ? $n > 1 { return E_ARG } }
    ? $id == D_XINT { ? $n >= XINT_LINES { return E_ARG } }
    ram imut $r: u16 = @_res_of($d)
    ? ($res_used & $r) != 0 { return E_RES }
    ram imut $p: u8 = @_pins_of($d)
    ? $res_pins != 0 {
        ? @pin_claim($p, $res_pins) == 0 { return E_RES }
    }
    $res_used | $r -> $res_used
    return 0
}

# Give back what @dev_claim took (an optional device that failed, `dev rm`),
# stopping the peripheral's interrupt.
@dev_unclaim($d: u8) {
    $res_used & ~@_res_of($d) -> $res_used
    ram imut $p: u8 = @_pins_of($d)
    ? $res_pins != 0 { @pin_free($p, $res_pins) }
    switch $dev_drv[$d] {
        D_PWM  -> { @_pwm_apply($dev_addr[$d], 0) }
        D_CNT  -> { @cnt_stop() }
        D_ACMP -> { @acmp_stop() }
        D_XINT -> { @xint_stop($dev_addr[$d]) }
        D_EXT  -> { @pin_ext_free($d) }
    }
}
