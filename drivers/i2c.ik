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
# I2C (TWI) master for the kernel. Every bus step waits for TWINT with a bound
# and returns the TWSR status code, so callers can tell an ACK from a NACK and
# a stuck bus from a slow one. Used by the external EEPROM block driver, the
# `i2c` command and the loadable-driver system calls.
#
# Status codes (TWSR & 0xF8, master mode):
#   0x08 START  0x10 repeated START
#   0x18 SLA+W ACK  0x20 SLA+W NACK  0x28 data ACK  0x30 data NACK
#   0x40 SLA+R ACK  0x48 SLA+R NACK  0x50 byte read, ACK sent  0x58 ... NACK sent
#   I2C_TIMEOUT (0) when TWINT did not rise within I2C_WAIT polls; the TWI
#   is then disabled and re-enabled to release the bus.

const I2C_TWBR:    u8  = 72      # SCL = F_CPU / (16 + 2*TWBR): 50 kHz at 8 MHz
const I2C_WAIT:    u16 = 4000    # TWINT polls per bus step (>= 9 SCL periods)
const I2C_TIMEOUT: u8  = 0

const I2C_ST_START:  u8 = 0x08
const I2C_ST_RSTART: u8 = 0x10
const I2C_ST_SLAW:   u8 = 0x18
const I2C_ST_DATAW:  u8 = 0x28
const I2C_ST_SLAR:   u8 = 0x40

const TWCR_INT:   u8 = 0x80      # TWINT
const TWCR_EA:    u8 = 0x40      # TWEA
const TWCR_START: u8 = 0xA4      # TWINT | TWSTA | TWEN
const TWCR_STOP:  u8 = 0x94      # TWINT | TWSTO | TWEN
const TWCR_SEND:  u8 = 0x84      # TWINT | TWEN
const TWCR_EN:    u8 = 0x04      # TWEN

ram mut $i2c_owned: u8 = 0       # a START was issued and no STOP yet

@i2c_init() {
    I2C_TWBR -> %TWI0_BAUD_REG
    %TWI0_STATUS_REG & 0xFC -> %TWI0_STATUS_REG   # prescaler 1
}

# Wait for the current bus step; return its status or I2C_TIMEOUT.
@_i2c_wait() -> u8 {
    loop 0..I2C_WAIT -> $i {
        ? (%TWI0_CTRL_REG & TWCR_INT) != 0 {
            return %TWI0_STATUS_REG & 0xF8
        }
    }
    # Bus stuck: drop the TWI so SDA/SCL are released, then re-enable it.
    0 -> %TWI0_CTRL_REG
    TWCR_EN -> %TWI0_CTRL_REG
    0 -> $i2c_owned
    return I2C_TIMEOUT
}

# START (or repeated START). Returns the status: 0x08 / 0x10 on success.
@i2c_start() -> u8 {
    ? $i2c_owned == 0 { @i2c_init() }
    TWCR_START -> %TWI0_CTRL_REG
    ram imut $st: u8 = @_i2c_wait()
    ? $st == I2C_ST_START { 1 -> $i2c_owned }
    ? $st == I2C_ST_RSTART { 1 -> $i2c_owned }
    return $st
}

@i2c_stop() {
    ? $i2c_owned != 0 {
        TWCR_STOP -> %TWI0_CTRL_REG
        0 -> $i2c_owned
    }
}

# Transmit one byte (address or data). Returns the status.
@i2c_tx($b: u8) -> u8 {
    $b -> %TWI0_DATA_REG
    TWCR_SEND -> %TWI0_CTRL_REG
    return @_i2c_wait()
}

# Receive one byte, answering ACK ($ack = 1, more bytes follow) or NACK.
# A timeout leaves the status in @i2c_rx_status and returns 0xFF.
ram mut $i2c_rx_st: u8 = 0
@i2c_rx($ack: u8) -> u8 {
    ? $ack != 0 { TWCR_SEND | TWCR_EA -> %TWI0_CTRL_REG } : { TWCR_SEND -> %TWI0_CTRL_REG }
    @_i2c_wait() -> $i2c_rx_st
    ? $i2c_rx_st == I2C_TIMEOUT { return 0xFF }
    return %TWI0_DATA_REG
}
@i2c_rx_status() -> u8 { return $i2c_rx_st }

# START + address byte ($sla = addr*2 + r/w). Returns 1 if the slave ACKed;
# otherwise the bus is released (STOP) and 0 is returned.
@i2c_select($sla: u8) -> u8 {
    ram imut $s: u8 = @i2c_start()
    ? $s != I2C_ST_START { ? $s != I2C_ST_RSTART { @i2c_stop() return 0 } }
    ram mut $want: u8 = I2C_ST_SLAW
    ? ($sla & 1) != 0 { I2C_ST_SLAR -> $want }
    ? @i2c_tx($sla) != $want {
        @i2c_stop()
        return 0
    }
    return 1
}

# Release the bus if a caller (e.g. a faulted driver op) left it owned.
@i2c_release() { @i2c_stop() }
