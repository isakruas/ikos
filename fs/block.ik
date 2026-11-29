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
# Block-storage layer. A filesystem addresses bytes within a device; the device
# id selects the backend:
#   0  on-chip EEPROM (the root filesystem, uses the whole 1 KB)
#   2  external I2C EEPROM (24Cxx) at 0x50, 16-bit word addresses

const DEV_ROOT: u8  = 0
const DEV_I2C:  u8  = 2
const PART_SIZE: u16 = 0x400
const I2C_ADDR:  u8  = 0x50
const EE_POLLS:  u16 = 2000    # ACK polls while a 24Cxx write cycle may run

# First block-device failure of the current command, per process (indexed by
# pid, NPROC entries): 0 = none, else dev + 1. Once a device has failed,
# further accesses to it in the same command are skipped (reads return 0xFF),
# so a half-done operation stops instead of writing a mix of good and bad
# data. The shell reports and clears it after each command line.
ram mut $blk_err: u8[3] = 0
# Set after a write to the 24Cxx: its internal write cycle (t_WR, up to 5 ms)
# may still be running, during which it NACKs its address.
ram mut $ee_busy: u8 = 0

@blk_error() -> u8 { return $blk_err[@getpid()] }
@blk_clear() { 0 -> $blk_err[@getpid()] }

@_blk_failed($dev: u8) -> u8 {
    ? $blk_err[@getpid()] == $dev + 1 { return 1 }
    return 0
}
@_blk_fail($dev: u8) {
    @i2c_release()
    ram imut $p: u8 = @getpid()
    ? $blk_err[$p] == 0 { $dev + 1 -> $blk_err[$p] }
}

# Address the 24Cxx for writing and send the 16-bit word address. Polls for the
# ACK while a write cycle may be in progress; a chip that never answers (absent,
# or stuck) makes this return 0 with the bus released.
@_ee_select($addr: u16) -> u8 {
    ram mut $tries: u16 = 1
    ? $ee_busy != 0 { EE_POLLS -> $tries }
    ram mut $ok: u8 = 0
    loop 0..$tries -> $t {
        ? @i2c_select(I2C_ADDR * 2) == 1 {
            1 -> $ok
            $tries -> $t
        }
    }
    ? $ok == 0 { return 0 }
    0 -> $ee_busy
    ? @i2c_tx(($addr / 256) & 0xFF) != I2C_ST_DATAW { @i2c_stop() return 0 }
    ? @i2c_tx($addr & 0xFF) != I2C_ST_DATAW { @i2c_stop() return 0 }
    return 1
}

@_i2c_read($addr: u16) -> u8 {
    ? @_blk_failed(DEV_I2C) == 1 { return 0xFF }
    ? @_ee_select($addr) == 0 { @_blk_fail(DEV_I2C) return 0xFF }
    ? @i2c_select(I2C_ADDR * 2 + 1) == 0 { @_blk_fail(DEV_I2C) return 0xFF }
    ram imut $v: u8 = @i2c_rx(0)
    ? @i2c_rx_status() != 0x58 { @_blk_fail(DEV_I2C) return 0xFF }
    @i2c_stop()
    return $v
}

@_i2c_write($addr: u16, $val: u8) {
    ? @_blk_failed(DEV_I2C) == 1 { return }
    ? @_ee_select($addr) == 0 { @_blk_fail(DEV_I2C) return }
    ? @i2c_tx($val) != I2C_ST_DATAW { @_blk_fail(DEV_I2C) return }
    @i2c_stop()
    1 -> $ee_busy
}

# 1 if the external EEPROM answers its address (waiting out a write cycle).
# Does not record a failure: used to probe for the device.
@blk_present($dev: u8) -> u8 {
    ? $dev != DEV_I2C { return 1 }
    ? @_ee_select(0) == 0 { return 0 }
    @i2c_stop()
    return 1
}

@blk_read($dev: u8, $addr: u16) -> u8 {
    switch $dev {
        DEV_I2C -> { return @_i2c_read($addr) }
        * -> {
            ram imut $base: u16 = $dev
            return @eeprom_read(($base * PART_SIZE) + $addr)
        }
    }
}
@blk_write($dev: u8, $addr: u16, $val: u8) {
    switch $dev {
        DEV_I2C -> { @_i2c_write($addr, $val) }
        * -> {
            ram imut $base: u16 = $dev
            @eeprom_write(($base * PART_SIZE) + $addr, $val)
        }
    }
}
