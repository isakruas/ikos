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
# Built-in driver `adc` (class pin): the 10-bit A/D converter, AVCC
# reference, 125 kHz conversion clock at 8 MHz.
#
#   rd ch      one conversion of channel ch (0..7), 0..1023
#
# A conversion that does not finish fails with E_BUS.

? target == atmega32 {
    const %ADMUX_R:  u8 = 0x27
    const %ADCSRA_R: u8 = 0x26
    const %ADCL_R:   u8 = 0x24
    const %ADCH_R:   u8 = 0x25
}
? target == atmega328p {
    const %ADMUX_R:  u8 = 0x7C
    const %ADCSRA_R: u8 = 0x7A
    const %ADCL_R:   u8 = 0x78
    const %ADCH_R:   u8 = 0x79
}
const ADC_EN:    u8  = 0x86    # ADEN | ADPS2..1 (prescaler 64)
const ADC_SC:    u8  = 0x40    # ADSC
const ADC_WAIT:  u16 = 2000    # status polls per conversion (13 ADC clocks)

ram mut $adc_val: u16 = 0
ram mut $adc_tmo: u8 = 0

# One conversion of channel $ch into $adc_val; $adc_tmo = 1 if it never ended.
@adc_sample($ch: u8) {
    0 -> $adc_tmo
    0x40 | ($ch & 0x07) -> %ADMUX_R
    ADC_EN | ADC_SC -> %ADCSRA_R
    loop 0..ADC_WAIT -> $i {
        ? (%ADCSRA_R & ADC_SC) == 0 {
            ram imut $lo: u16 = %ADCL_R
            ram imut $hi: u16 = %ADCH_R
            $lo + ($hi * 256) -> $adc_val
            return
        }
    }
    1 -> $adc_tmo
}

@adc_op($op: u8, $a: u16) -> u16 {
    ? $op == DOP_INIT {
        ADC_EN -> %ADCSRA_R
        return 0
    }
    ? $op != DOP_RD { @dev_fail(E_NOOP) return 0 }
    ? $a > 7 { @dev_fail(E_ARG) return 0 }
    @adc_sample($a & 0x07)
    ? $adc_tmo == 1 { @dev_fail(E_BUS) return 0 }
    return @dev_result($adc_val)
}
