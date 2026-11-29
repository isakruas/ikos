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
# Name tables in flash. Each table is a list of NUL-terminated names closed by
# an empty name; an entry's position is its index. All tables live in one
# function because a flash string cannot be passed by pointer.
#
#   NT_CMD  shell commands (shell/commands.ik: @_cmd_dispatch)
#   NT_DRV  built-in drivers, index + 1 = driver id (kernel/dev.ik: D_*)
#   NT_CLS  device classes, index + 1 = class id (kernel/dev.ik: C_*)
#   NT_CFG  /etc/boot keywords (kernel/post.ik)
#   NT_OP   io operation words, index = DOP_*
#   NT_KW   other words (KW_*)

const NT_CMD: u8 = 0
const NT_DRV: u8 = 1
const NT_CLS: u8 = 2
const NT_CFG: u8 = 3
const NT_OP:  u8 = 4
const NT_KW:  u8 = 5

# NT_KW entries.
const KW_OPT:  u8 = 0
const KW_ADD:  u8 = 1
const KW_RM:   u8 = 2
const KW_BOOT: u8 = 3
const KW_UBRR: u8 = 4
const KW_DRV:  u8 = 5
const KW_ETC:  u8 = 6
const KW_LAST: u8 = 7
const KW_POST: u8 = 8
const KW_OFF:  u8 = 9

@_nt_char($t: u8, $i: u16) -> u8 {
    flash str $CMD = "set\x00if\x00rep\x00ps\x00up\x00cls\x00say\x00pwd\x00cd\x00ls\x00mkd\x00new\x00cat\x00rm\x00cp\x00mv\x00fmt\x00mnt\x00umnt\x00run\x00peek\x00poke\x00slp\x00kill\x00hex\x00drv\x00io\x00dev\x00con\x00setup\x00\x00"
    flash str $DRV = "uart\x00i2c\x00spi\x00gpio\x00adc\x00pwm\x00cnt\x00acmp\x00xint\x00ee\x00at24\x00\x00"
    flash str $CLS = "chr\x00bus\x00pin\x00blk\x00val\x00out\x00\x00"
    flash str $CFG = "dev\x00con\x00fs\x00run\x00\x00"
    flash str $KW = "opt\x00add\x00rm\x00boot\x00ubrr\x00drv\x00etc\x00last\x00POST E\x00off\x00\x00"
    switch $t {
        NT_CMD -> { return $CMD[$i] }
        NT_DRV -> { return $DRV[$i] }
        NT_CLS -> { return $CLS[$i] }
        NT_CFG -> { return $CFG[$i] }
    }
    return $KW[$i]
}

# Index of the NUL-terminated name at $s in table $t, or 0xFF.
@nt_find($t: u8, $s: ptr ram u8) -> u8 {
    ram mut $pos: u16 = 0
    loop 0..64 -> $idx {
        ? @_nt_char($t, $pos) == 0 { return 0xFF }
        ram mut $eq: u8 = 1
        ram mut $i: u16 = 0
        loop 0..16 -> $k {
            ram imut $c: u8 = @_nt_char($t, $pos + $i)
            ? $c != *($s + $i) { 0 -> $eq }
            $i + 1 -> $i
            ? $c == 0 { 16 -> $k }
        }
        ? $eq == 1 { return $idx & 0xFF }
        $pos + $i -> $pos
    }
    return 0xFF
}

# Print entry $n of table $t.
@nt_put($t: u8, $n: u8) {
    ram mut $pos: u16 = 0
    ram mut $k: u8 = 0
    loop 0..512 -> $guard {
        ram imut $c: u8 = @_nt_char($t, $pos)
        ? $k == $n {
            ? $c == 0 { return }
            @putc($c)
        } : {
            ? $c == 0 {
                ? @_nt_char($t, $pos + 1) == 0 { return }
                $k + 1 -> $k
            }
        }
        $pos + 1 -> $pos
    }
}

# Is the NUL-terminated word at $s entry $n of table $t?
@nt_is($t: u8, $n: u8, $s: ptr ram u8) -> u8 {
    ? @nt_find($t, $s) == $n { return 1 }
    return 0
}

# Copy entry $n of table $t into NAME_BUF, NUL padded to FS_NAMELEN, for
# @fs_child.
@nt_name($t: u8, $n: u8) {
    ram ptr u8 $nb = NAME_BUF
    ram mut $pos: u16 = 0
    ram mut $k: u8 = 0
    loop 0..512 -> $guard {
        ? $k == $n { 512 -> $guard } : {
            ? @_nt_char($t, $pos) == 0 { $k + 1 -> $k }
            $pos + 1 -> $pos
        }
    }
    ram mut $done: u8 = 0
    loop 0..(FS_NAMELEN + 1) -> $j {
        ram mut $c: u8 = 0
        ? $done == 0 {
            @_nt_char($t, $pos + $j) -> $c
            ? $c == 0 { 1 -> $done }
        }
        $c -> *($nb + $j)
    }
}
