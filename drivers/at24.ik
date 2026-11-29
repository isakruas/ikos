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
# Built-in driver `at24` (class blk): a 24Cxx serial EEPROM on the `i2c` bus,
# addressed with two address bytes (24C32 .. 24C512). It is also the boot disk
# driver: the kernel reads the boot volume through it before any configuration
# exists (see kernel/post.ik).
#
#   rd a       byte at address a
#   wr a b     write byte b at address a
#   ctl 0      1 if the chip acknowledges its address, else 0
#
# After a write the chip runs its internal write cycle (t_WR, up to 5 ms) and
# does not acknowledge its address until it is done; the next access polls for
# the ACK. A chip that never answers, or a NACK during a transfer, fails the op
# with E_NACK; a stuck bus fails it with E_BUS.

const AT24_POLLS: u16 = 2000     # ACK polls while a write cycle may run

ram mut $at24_busy: u8 = 0      # 7-bit address of the chip in a write cycle

# START + address the chip, then send the two memory address bytes.
@_at24_select($sla: u8, $addr: u16) -> u8 {
    ram mut $tries: u16 = 1
    ? $at24_busy == $sla { AT24_POLLS -> $tries }
    ram mut $ok: u8 = 0
    loop 0..$tries -> $t {
        ? @i2c_select($sla * 2) == 1 {
            1 -> $ok
            $tries -> $t
        }
    }
    ? $ok == 0 { return 0 }
    ? $at24_busy == $sla { 0 -> $at24_busy }
    ? @i2c_tx(($addr / 256) & 0xFF) != I2C_ST_DATAW { @i2c_stop() return 0 }
    ? @i2c_tx($addr & 0xFF) != I2C_ST_DATAW { @i2c_stop() return 0 }
    return 1
}

@_at24_err() {
    ? @i2c_timed_out() == 1 { @dev_fail(E_BUS) } : { @dev_fail(E_NACK) }
    @i2c_release()
}

@at24_op($sla: u8, $op: u8, $a: u16, $b: u16) -> u16 {
    switch $op {
        DOP_INIT -> {
            ? @_at24_select($sla, 0) == 0 { @_at24_err() return 0 }
            @i2c_stop()
        }
        DOP_RD -> {
            ? @_at24_select($sla, $a) == 0 { @_at24_err() return 0xFF }
            ? @i2c_select($sla * 2 + 1) == 0 { @_at24_err() return 0xFF }
            ram imut $v: u8 = @i2c_rx(0)
            ? @i2c_rx_status() != I2C_ST_RXNACK { @_at24_err() return 0xFF }
            @i2c_stop()
            return @dev_result($v)
        }
        DOP_WR -> {
            ? @_at24_select($sla, $a) == 0 { @_at24_err() return 0 }
            ? @i2c_tx($b & 0xFF) != I2C_ST_DATAW { @_at24_err() return 0 }
            @i2c_stop()
            $sla -> $at24_busy
        }
        DOP_CTL -> {
            ? $a != 0 { @dev_fail(E_NOOP) return 0 }
            ram mut $p: u16 = 0
            ? @_at24_select($sla, 0) == 1 {
                @i2c_stop()
                1 -> $p
            }
            return @dev_result($p)
        }
    }
    return 0
}
