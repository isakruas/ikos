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
# Extension drivers. An extension is a small bytecode image (IKD) stored as
# /drv/<name> on the boot disk. A device declared with an extension driver
# (kernel/post.ik) records where its image lives; the image is read into one of
# DRV_SLOTS SRAM code slots when the device is first used, evicted least
# recently used, and re-read on the next use. The interpreter below checks
# every stack, data, jump and pin access, so a broken or hostile image can only
# fault its own operation. Extensions reach hardware only through the built-in
# drivers (the I2C master, SPI, GPIO, ADC) via system calls.
#
# Image layout (little endian, IKD version 1):
#   0..3   'I' 'K' 'D' 1         magic + version
#   4      code length (1..DRV_CODE)
#   5      CRC-8 (std/crc @crc8, poly 0x8C) of the code bytes
#   6..9   entry offsets of ops 0..3 (init, rd, wr, ctl); 0xFF = not provided
#   10     data bytes used (0..DEV_DATA)
#   11     flags: bit 0 = results are signed; bits 4..6 = device class
#          (C_*; 0 = val)
#   12..   code
#
# The machine is a 16-bit stack machine: an operand stack of VM_STACK words,
# a return stack of VM_RSTACK code offsets, DEV_DATA bytes of data private to
# the device (several devices can share one image), the device's address and
# parameter, and two call arguments (a, b). An op ends at END or at a RET with
# an empty return stack; a value left on the operand stack is the op's result.

const DRV_SLOTS: u8   = 2      # drivers resident at once (LRU eviction)
const DRV_CODE:  u16  = 128    # max code bytes per driver
const DRV_HDR:   u16  = 12     # image header bytes
const DRV_OPS:   u16  = 4      # entry points per driver
const VM_STACK:  u8   = 12     # operand stack depth (words)
const VM_RSTACK: u8   = 6      # return stack depth
const VM_BUDGET: u16  = 20000  # instructions per op before it is aborted

# Opcodes. Operand bytes follow the opcode where noted.
const OP_END:   u8 = 0x00
const OP_LIT:   u8 = 0x01      # imm8           -> v
const OP_LIT16: u8 = 0x02      # lo hi          -> v
const OP_ARGA:  u8 = 0x03      #                -> a
const OP_ARGB:  u8 = 0x04      #                -> b
const OP_LD:    u8 = 0x05      # n              -> data[n]
const OP_ST:    u8 = 0x06      # n          v   ->            data[n] = v & 0xFF
const OP_DUP:   u8 = 0x07
const OP_DROP:  u8 = 0x08
const OP_SWAP:  u8 = 0x09
const OP_OVER:  u8 = 0x0A
const OP_ADD:   u8 = 0x10      # binary ops: x y -> x op y
const OP_SUB:   u8 = 0x11
const OP_MUL:   u8 = 0x12
const OP_DIV:   u8 = 0x13      # unsigned; y == 0 faults
const OP_MOD:   u8 = 0x14
const OP_AND:   u8 = 0x15
const OP_OR:    u8 = 0x16
const OP_XOR:   u8 = 0x17
const OP_SHL:   u8 = 0x18      # x << (y & 15)
const OP_SHR:   u8 = 0x19      # x >> (y & 15), logical
const OP_EQ:    u8 = 0x1B      # 1 / 0
const OP_LT:    u8 = 0x1C      # unsigned
const OP_GT:    u8 = 0x1D      # unsigned
const OP_NOT:   u8 = 0x1A      # unary: ~x
const OP_SEX:   u8 = 0x1E      # unary: sign-extend the low byte
const OP_JMP:   u8 = 0x20      # off
const OP_JZ:    u8 = 0x21      # off        v   ->            jump if v == 0
const OP_JNZ:   u8 = 0x22      # off        v   ->            jump if v != 0
const OP_CALL:  u8 = 0x23      # off
const OP_RET:   u8 = 0x24
const OP_LDC:   u8 = 0x25      # off        i   -> code[off + i]  (tables)
const OP_SYS:   u8 = 0x30      # n          (see @_vm_sys)

# Fault codes, printed as "!<code>" by the shell.
const VMF_OVER:   u8 = 1       # operand stack overflow
const VMF_UNDER:  u8 = 2       # operand stack underflow
const VMF_OPCODE: u8 = 3       # unknown opcode or syscall
const VMF_PC:     u8 = 4       # fetch or jump outside the code
const VMF_BUDGET: u8 = 5       # instruction budget exhausted
const VMF_IO:     u8 = 6       # pin, peripheral or bus not available to the driver
const VMF_DIV:    u8 = 7       # division by zero
const VMF_CALL:   u8 = 8       # return stack overflow
const VMF_DATA:   u8 = 9       # data index out of range
const VMF_BUSY:   u8 = 10      # interpreter already running (another process)
const VMF_DEV:    u8 = 11      # the driver reported a device error (SYS FAIL)
const VMF_BUS:    u8 = 12      # TWI bus timeout
const VMF_ARG:    u8 = 15      # the op's argument is out of range (SYS BADARG)
const VM_NOOP:    u8 = 0xFF    # the driver does not provide the op

ram mut $drv_code:  u8[256] = 0    # DRV_SLOTS * DRV_CODE
ram mut $drv_entry: u8[8]   = 0    # DRV_SLOTS * DRV_OPS
ram mut $drv_len:   u8[2]   = 0    # code length; 0 = free slot
ram mut $drv_age:   u8[2]   = 0    # LRU stamp
ram mut $drv_hflags: u8[2]  = 0    # image flags (header byte 11)
ram mut $drv_src:   u16[2]  = 0    # packed location of the image file
ram mut $drv_vol:   u16[2]  = 0    # volume id of that volume at load time
ram mut $drv_crc:   u8[2]   = 0    # image CRC (header byte 5)
ram mut $drv_clock: u8      = 0

ram mut $vm_stk:   u16[12] = 0
ram mut $vm_rstk:  u8[6]   = 0
ram mut $vm_sp:    u8  = 0
ram mut $vm_rp:    u8  = 0
ram mut $vm_pc:    u16 = 0
ram mut $vm_cb:    u16 = 0         # code base of the running slot
ram mut $vm_db:    u16 = 0         # data base of the running device
ram mut $vm_dev:   u8  = 0         # the running device
ram mut $vm_clen:  u16 = 0
ram mut $vm_fault: u8  = 0
ram mut $vm_busy:  u8  = 0

# ---------------------------------------------------------------------------
# Interpreter
# ---------------------------------------------------------------------------

@_vm_push($v: u16) {
    ? $vm_sp >= VM_STACK {
        VMF_OVER -> $vm_fault
        return
    }
    $v -> $vm_stk[$vm_sp]
    $vm_sp + 1 -> $vm_sp
}

@_vm_pop() -> u16 {
    ? $vm_sp == 0 {
        VMF_UNDER -> $vm_fault
        return 0
    }
    $vm_sp - 1 -> $vm_sp
    return $vm_stk[$vm_sp]
}

@_vm_fetch() -> u8 {
    ? $vm_pc >= $vm_clen {
        VMF_PC -> $vm_fault
        return 0
    }
    ram imut $b: u8 = $drv_code[$vm_cb + $vm_pc]
    $vm_pc + 1 -> $vm_pc
    return $b
}

@_vm_jump($t: u16) {
    ? $t >= $vm_clen {
        VMF_PC -> $vm_fault
        return
    }
    $t -> $vm_pc
}

@_vm_data($n: u8) -> u16 {
    ? $n >= DEV_DATA {
        VMF_DATA -> $vm_fault
        return 0
    }
    return $vm_db + $n
}

@_vm_alu($op: u8) {
    ? $op == OP_NOT {
        @_vm_push(~@_vm_pop())
        return
    }
    ? $op == OP_SEX {
        ram mut $v: u16 = @_vm_pop() & 0xFF
        ? $v >= 128 { $v | 0xFF00 -> $v }
        @_vm_push($v)
        return
    }
    ram imut $y: u16 = @_vm_pop()
    ram imut $x: u16 = @_vm_pop()
    ram mut $r: u16 = 0
    switch $op {
        OP_ADD -> { $x + $y -> $r }
        OP_SUB -> { $x - $y -> $r }
        OP_MUL -> { $x * $y -> $r }
        OP_DIV -> {
            ? $y == 0 { VMF_DIV -> $vm_fault return }
            $x / $y -> $r
        }
        OP_MOD -> {
            ? $y == 0 { VMF_DIV -> $vm_fault return }
            $x - (($x / $y) * $y) -> $r
        }
        OP_AND -> { $x & $y -> $r }
        OP_OR  -> { $x | $y -> $r }
        OP_XOR -> { $x ^ $y -> $r }
        OP_SHL -> {
            $x -> $r
            loop 0..($y & 15) -> $i { $r * 2 -> $r }
        }
        OP_SHR -> {
            $x -> $r
            loop 0..($y & 15) -> $i { $r / 2 -> $r }
        }
        OP_EQ -> { ? $x == $y { 1 -> $r } }
        OP_LT -> { ? $x < $y { 1 -> $r } }
        OP_GT -> { ? $x > $y { 1 -> $r } }
        * -> {
            VMF_OPCODE -> $vm_fault
            return
        }
    }
    @_vm_push($r)
}

# System calls (OP_SYS n). Stack effects in brackets. TWI calls go through the
# kernel I2C master (drivers/i2c.ik); a bus timeout faults the op (VMF_BUS).
#   0 START  [-> st]      TWI start / repeated start, push TWSR status
#   1 STOP   []           TWI stop
#   2 TX     [v -> st]    TWI write byte, push TWSR status
#   3 RXA    [-> v]       TWI read byte, ACK
#   4 RXN    [-> v]       TWI read byte, NACK
#   5 SPI    [v -> v]     SPI transfer (needs an `spi` device)
#   6 PIN    [p -> v]     read pin p
#   7 SETP   [p v ->]     drive pin p (makes it an output)
#   8 SLEEP  [ticks ->]   sleep, yielding to other processes (ends an open
#                         TWI transaction first)
#   9 PUTC   [c ->]       print a character
#   10 PUTU  [v ->]       print unsigned decimal
#   11 PUTX  [v ->]       print hexadecimal
#   12 PUTI  [v ->]       print signed decimal
#   13 ADC   [ch -> v]    10-bit conversion (needs an `adc` device)
#   14 TICKS [-> t]       scheduler ticks since boot
#   15 FAIL  []           end the op with VMF_DEV (device did not respond)
#   16 MODE  [p m ->]     pin mode: 0 input, 1 input + pull-up, 2 output
#   17 ADDR  [-> a]       the device's address (first number in its line)
#   18 PAR   [-> p]       the device's parameter
#   19 CLAIM [p ->]       reserve pin p for this device (GPIO refuses it after)
#   20 PWM   [ch v ->]    set PWM channel ch to duty v (needs a `pwm` device)
#   21 BADARG []          end the op with VMF_ARG (argument out of range)
# Pins a built-in device or another extension device holds fault the op with
# VMF_IO.
# TWI status / received byte to the operand stack; a bus timeout faults.
@_vm_twi_status($st: u8) {
    ? $st == I2C_TIMEOUT {
        VMF_BUS -> $vm_fault
        return
    }
    @_vm_push($st)
}
@_vm_twi_byte($v: u8) {
    ? @i2c_rx_status() == I2C_TIMEOUT {
        VMF_BUS -> $vm_fault
        return
    }
    @_vm_push($v)
}

@_vm_pin($p: u16) -> u8 {
    ? $p >= 32 { VMF_IO -> $vm_fault return 0 }
    ram imut $pin: u8 = $p & 0xFF
    ? @_gpio_base($pin / 8) == 0 { VMF_IO -> $vm_fault return 0 }
    ? (@_bit($pin) & $pin_res[$pin / 8]) != 0 { VMF_IO -> $vm_fault return 0 }
    ram imut $o: u8 = @pin_owner($pin)
    ? $o != 0 { ? $o != $vm_dev + 1 { VMF_IO -> $vm_fault return 0 } }
    return 1
}

@_vm_sys($n: u8) {
    switch $n {
        0 -> { @_vm_twi_status(@i2c_start()) }
        1 -> { @i2c_stop() }
        2 -> { @_vm_twi_status(@i2c_tx(@_vm_pop() & 0xFF)) }
        3 -> { @_vm_twi_byte(@i2c_rx(1)) }
        4 -> { @_vm_twi_byte(@i2c_rx(0)) }
        5 -> {
            ram imut $v: u16 = @_vm_pop()
            ? $spi_on == 0 { VMF_IO -> $vm_fault return }
            ram imut $r: u8 = @spi_xfer($v & 0xFF)
            ? $spi_tmo == 1 { VMF_BUS -> $vm_fault return }
            @_vm_push($r)
        }
        6 -> {
            ram imut $p: u16 = @_vm_pop()
            ? @_vm_pin($p) == 1 { @_vm_push(@pin_read($p & 0xFF)) }
        }
        7 -> {
            ram imut $v2: u16 = @_vm_pop()
            ram imut $p2: u16 = @_vm_pop()
            ? @_vm_pin($p2) == 1 { @pin_write($p2 & 0xFF, $v2 & 0xFF) }
        }
        8 -> {
            @i2c_stop()
            @sys_sleep(@_vm_pop())
        }
        9 -> { @putc(@_vm_pop() & 0xFF) }
        10 -> { @put_u16(@_vm_pop()) }
        11 -> { @put_hex(@_vm_pop()) }
        12 -> {
            ram mut $v3: u16 = @_vm_pop()
            ? $v3 >= 0x8000 {
                @putc(45)
                0 - $v3 -> $v3
            }
            @put_u16($v3)
        }
        13 -> {
            ram imut $ch: u16 = @_vm_pop()
            ? ($res_used & R_ADC) == 0 { VMF_IO -> $vm_fault return }
            ? $ch > 7 { VMF_IO -> $vm_fault return }
            @adc_sample($ch & 0x07)
            ? $adc_tmo == 1 { VMF_BUS -> $vm_fault return }
            @_vm_push($adc_val)
        }
        14 -> { @_vm_push(@uptime()) }
        15 -> { VMF_DEV -> $vm_fault }
        16 -> {
            ram imut $m: u16 = @_vm_pop()
            ram imut $p3: u16 = @_vm_pop()
            ? $m > 2 { VMF_IO -> $vm_fault return }
            ? @_vm_pin($p3) == 1 { @pin_mode($p3 & 0xFF, $m & 0xFF) }
        }
        17 -> { @_vm_push($dev_addr[$vm_dev]) }
        18 -> { @_vm_push($dev_par[$vm_dev]) }
        19 -> {
            ram imut $p4: u16 = @_vm_pop()
            ? @_vm_pin($p4) == 1 {
                ? @pin_ext_claim($p4 & 0xFF, $vm_dev) == 0 { VMF_IO -> $vm_fault }
            }
        }
        20 -> {
            ram imut $dv: u16 = @_vm_pop()
            ram imut $pc: u16 = @_vm_pop()
            ? @pwm_set($pc, $dv) == 0 { VMF_IO -> $vm_fault }
        }
        21 -> { VMF_ARG -> $vm_fault }
        * -> { VMF_OPCODE -> $vm_fault }
    }
}

# Execute one instruction; returns 0 when the op has finished.
@_vm_step($a: u16, $b: u16) -> u8 {
    ram imut $op: u8 = @_vm_fetch()
    ? $vm_fault != 0 { return 0 }
    ? $op >= OP_ADD {
        ? $op <= OP_SEX {
            @_vm_alu($op)
            return 1
        }
    }
    switch $op {
        OP_END -> { return 0 }
        OP_LIT -> { @_vm_push(@_vm_fetch()) }
        OP_LIT16 -> {
            ram imut $lo: u16 = @_vm_fetch()
            ram imut $hi: u16 = @_vm_fetch()
            @_vm_push($lo + ($hi * 256))
        }
        OP_ARGA -> { @_vm_push($a) }
        OP_ARGB -> { @_vm_push($b) }
        OP_LD -> {
            ram imut $i: u16 = @_vm_data(@_vm_fetch())
            @_vm_push($dev_data[$i])
        }
        OP_ST -> {
            ram imut $i: u16 = @_vm_data(@_vm_fetch())
            ram imut $v: u16 = @_vm_pop()
            ? $vm_fault == 0 { ($v & 0xFF) -> $dev_data[$i] }
        }
        OP_DUP -> {
            ram imut $v: u16 = @_vm_pop()
            @_vm_push($v)
            @_vm_push($v)
        }
        OP_DROP -> { @_vm_pop() }
        OP_SWAP -> {
            ram imut $y: u16 = @_vm_pop()
            ram imut $x: u16 = @_vm_pop()
            @_vm_push($y)
            @_vm_push($x)
        }
        OP_OVER -> {
            ram imut $y: u16 = @_vm_pop()
            ram imut $x: u16 = @_vm_pop()
            @_vm_push($x)
            @_vm_push($y)
            @_vm_push($x)
        }
        OP_JMP -> { @_vm_jump(@_vm_fetch()) }
        OP_JZ -> {
            ram imut $t: u16 = @_vm_fetch()
            ? @_vm_pop() == 0 { @_vm_jump($t) }
        }
        OP_JNZ -> {
            ram imut $t: u16 = @_vm_fetch()
            ? @_vm_pop() != 0 { @_vm_jump($t) }
        }
        OP_CALL -> {
            ram imut $t: u16 = @_vm_fetch()
            ? $vm_rp >= VM_RSTACK { VMF_CALL -> $vm_fault return 0 }
            ($vm_pc & 0xFF) -> $vm_rstk[$vm_rp]
            $vm_rp + 1 -> $vm_rp
            @_vm_jump($t)
        }
        OP_RET -> {
            ? $vm_rp == 0 { return 0 }
            $vm_rp - 1 -> $vm_rp
            $vm_rstk[$vm_rp] -> $vm_pc
        }
        OP_SYS -> { @_vm_sys(@_vm_fetch()) }
        OP_LDC -> {
            ram imut $o: u16 = @_vm_fetch() + @_vm_pop()
            ? $o >= $vm_clen { VMF_PC -> $vm_fault return 0 }
            @_vm_push($drv_code[$vm_cb + $o])
        }
        * -> { VMF_OPCODE -> $vm_fault }
    }
    return 1
}

# Run op $op (0..3) of the driver in slot $s with arguments $a, $b. Returns 0
# on success, VM_NOOP if the driver has no such op, or a VMF_* fault code. On
# success the op's result, if any, is on the operand stack (@vm_result).
@vm_call($s: u8, $op: u8, $a: u16, $b: u16, $d: u8) -> u8 {
    ? $vm_busy != 0 { return VMF_BUSY }
    ram imut $entry: u8 = $drv_entry[($s * DRV_OPS) + $op]
    ? $entry == 0xFF { return VM_NOOP }
    1 -> $vm_busy
    $s * DRV_CODE -> $vm_cb
    $d * DEV_DATA -> $vm_db
    $d -> $vm_dev
    $drv_len[$s] -> $vm_clen
    $entry -> $vm_pc
    0 -> $vm_sp
    0 -> $vm_rp
    0 -> $vm_fault
    ram mut $rc: u8 = VMF_BUDGET
    loop 0..VM_BUDGET -> $n {
        ? @_vm_step($a, $b) == 0 {
            $vm_fault -> $rc
            VM_BUDGET -> $n
        } : {
            ? $vm_fault != 0 {
                $vm_fault -> $rc
                VM_BUDGET -> $n
            }
        }
    }
    # An op that faulted (or forgot) may still own the TWI bus.
    @i2c_release()
    0 -> $vm_busy
    return $rc
}

# 1 if the last successful op left a result; the value is @vm_result().
@vm_has_result() -> u8 {
    ? $vm_sp == 0 { return 0 }
    return 1
}
@vm_result() -> u16 { return $vm_stk[$vm_sp - 1] }

# ---------------------------------------------------------------------------
# Loader
# ---------------------------------------------------------------------------

# Copy the NUL-terminated name at $s into NAME_BUF, NUL padded to
# FS_NAMELEN, for @fs_child.
@_drv_setname($s: ptr ram u8) {
    ram ptr u8 $nb = NAME_BUF
    ram mut $done: u8 = 0
    loop 0..FS_NAMELEN -> $j {
        ram mut $c: u8 = 0
        ? $done == 0 {
            *($s + $j) -> $c
            ? $c == 0 { 1 -> $done }
        }
        $c -> *($nb + $j)
    }
    0 -> *($nb + FS_NAMELEN)
}

# Node of the /drv directory on volume $dev, or 0xFFFF.
@_drv_dir($dev: u8) -> u16 {
    @nt_name(NT_KW, KW_DRV)
    ram imut $d: u16 = @fs_child($dev, 0)
    ? $d == 0xFFFF { return 0xFFFF }
    ? @fs_type($dev, $d) != FS_DIR { return 0xFFFF }
    return $d
}

# Location of the image /drv/<$name> on volume $dev, or 0xFFFF.
@drv_lookup($dev: u8, $name: ptr ram u8) -> u16 {
    ? @fs_ok($dev) == 0 { return 0xFFFF }
    ram imut $d: u16 = @_drv_dir($dev)
    ? $d == 0xFFFF { return 0xFFFF }
    @_drv_setname($name)
    ram imut $n: u16 = @fs_child($dev, $d)
    ? $n == 0xFFFF { return 0xFFFF }
    ? @fs_type($dev, $n) != FS_FILE { return 0xFFFF }
    return @loc($dev, $n)
}

# Slot holding the image at $loc, or 0xFF.
@_drv_slot_of($loc: u16) -> u8 {
    loop 0..DRV_SLOTS -> $s {
        ? $drv_len[$s] != 0 { ? $drv_src[$s] == $loc { return $s & 0xFF } }
    }
    return 0xFF
}

# drv: the built-in drivers ("<name> -"), then the extension images in /drv
# on the boot disk ("<name> <bytes>", " *" when resident).
@drv_index() {
    loop 0..D_AT24 -> $i {
        @nt_put(NT_DRV, $i & 0xFF)
        @putc(32)
        @putc(45)
        @nl()
    }
    ram imut $dev: u8 = $boot_dev
    ? @fs_ok($dev) == 0 { return }
    ram imut $d: u16 = @_drv_dir($dev)
    ? $d == 0xFFFF { return }
    loop 0..@fs_nnodes($dev) -> $i {
        ? @fs_is_child($dev, $i, $d) == 1 {
            ? @fs_type($dev, $i) == FS_FILE {
                loop 0..FS_NAMELEN -> $j {
                    ram imut $c: u8 = @fs_name_byte($dev, $i, $j)
                    ? $c != 0 { @putc($c) }
                }
                @putc(32)
                @put_u16(@fs_len($dev, $i))
                ? @_drv_slot_of(@loc($dev, $i)) != 0xFF {
                    @putc(32)
                    @putc(42)
                }
                @nl()
            }
        }
    }
}

# Least recently used slot, or a free one.
@_drv_victim() -> u8 {
    ram mut $best: u8 = 0
    ram mut $oldest: u8 = 0
    loop 0..DRV_SLOTS -> $s {
        ? $drv_len[$s] == 0 { return $s & 0xFF }
        ram imut $age: u8 = ($drv_clock - $drv_age[$s]) & 0xFF
        ? $age >= $oldest {
            $age -> $oldest
            ($s & 0xFF) -> $best
        }
    }
    return $best
}

@_drv_touch($s: u8) {
    ($drv_clock + 1) & 0xFF -> $drv_clock
    $drv_clock -> $drv_age[$s]
}

# Is slot $s still a copy of its image? The volume must be the one it was read
# from (same volume id), the node must still be a file and its CRC byte must
# match; a swapped EEPROM or a rewritten image fails this and is re-read.
@_drv_fresh($s: u8) -> u8 {
    ram imut $src: u16 = $drv_src[$s]
    ram imut $dev: u8 = @loc_dev($src)
    ram imut $node: u16 = @loc_node($src)
    ? @fs_volid($dev) != $drv_vol[$s] { return 0 }
    ? @fs_type($dev, $node) != FS_FILE { return 0 }
    ? @fs_data_byte($dev, $node, 5) != $drv_crc[$s] { return 0 }
    return 1
}

# Read and validate the image at $loc into a slot. Returns the slot, or 0xFF
# with the reason in $drv_err (E_LOAD for a missing or malformed image).
ram mut $drv_err: u8 = 0
@_drv_read($loc: u16) -> u8 {
    E_LOAD -> $drv_err
    ? $vm_busy != 0 {
        VMF_BUSY -> $drv_err
        return 0xFF
    }
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $node: u16 = @loc_node($loc)
    ? @fs_type($dev, $node) != FS_FILE { return 0xFF }
    ram imut $flen: u16 = @fs_len($dev, $node)
    ? $flen <= DRV_HDR { return 0xFF }
    ram mut $h: u8[12] = 0
    loop 0..DRV_HDR -> $k { @fs_data_byte($dev, $node, $k) -> $h[$k] }
    ? $h[0] != 73 { return 0xFF }       # 'I'
    ? $h[1] != 75 { return 0xFF }       # 'K'
    ? $h[2] != 68 { return 0xFF }       # 'D'
    ? $h[3] != 1 { return 0xFF }        # version
    ram imut $clen: u16 = $h[4]
    ? $clen == 0 { return 0xFF }
    ? $clen > DRV_CODE { return 0xFF }
    ? $flen != DRV_HDR + $clen { return 0xFF }
    ? $h[10] > DEV_DATA { return 0xFF }
    ? (($h[11] / 16) & 7) > C_OUT { return 0xFF }
    loop 0..DRV_OPS -> $k {
        ram imut $e: u8 = $h[6 + $k]
        ? $e != 0xFF { ? $e >= $clen { return 0xFF } }
    }
    ram imut $s: u8 = @_drv_victim()
    0 -> $drv_len[$s]
    ram imut $cb: u16 = $s * DRV_CODE
    loop 0..$clen -> $k {
        @fs_data_byte($dev, $node, DRV_HDR + $k) -> $drv_code[$cb + $k]
    }
    ? @dev_err() != 0 { return 0xFF }
    ? @crc8(&$drv_code[$cb], $clen) != $h[5] { return 0xFF }
    loop 0..DRV_OPS -> $k { $h[6 + $k] -> $drv_entry[($s * DRV_OPS) + $k] }
    $h[11] -> $drv_hflags[$s]
    $loc -> $drv_src[$s]
    @fs_volid($dev) -> $drv_vol[$s]
    $h[5] -> $drv_crc[$s]
    ($clen & 0xFF) -> $drv_len[$s]
    0 -> $drv_err
    return $s
}

# Slot with device $d's image, reading it if it is not resident or stale.
# Takes the device's class and sign flag from the image header.
@drv_attach($d: u8) -> u8 {
    ram imut $loc: u16 = $dev_src[$d]
    # The image was found on one volume; on another (a swapped disk) the
    # location means nothing until the device is declared again.
    E_LOAD -> $drv_err
    ? @fs_volid(@loc_dev($loc)) != $dev_vol[$d] { return 0xFF }
    ram mut $s: u8 = @_drv_slot_of($loc)
    ? $s != 0xFF {
        ? @_drv_fresh($s) == 0 {
            ? $vm_busy == 0 { 0 -> $drv_len[$s] }
            0xFF -> $s
        }
    }
    ? $s == 0xFF {
        @_drv_read($loc) -> $s
        ? $s == 0xFF { return 0xFF }
    }
    @_drv_touch($s)
    ram imut $f: u8 = $drv_hflags[$s]
    ram mut $c: u8 = ($f / 16) & 7
    ? $c == 0 { C_VAL -> $c }
    $c -> $dev_cls[$d]
    ($dev_flags[$d] & ~DF_SIGNED) | ($f & DF_SIGNED) -> $dev_flags[$d]
    return $s
}

# Run op $op of extension device $d.
@ext_op($d: u8, $op: u8, $a: u16, $b: u16) -> u16 {
    ram imut $s: u8 = @drv_attach($d)
    $d -> $dev_cur
    ? $s == 0xFF {
        @dev_fail($drv_err)
        return 0
    }
    ram imut $rc: u8 = @vm_call($s, $op, $a, $b, $d)
    $d -> $dev_cur
    0 -> $dev_res
    ? $rc == VM_NOOP {
        ? $op != DOP_INIT { @dev_fail(E_NOOP) }
        return 0
    }
    ? $rc != 0 {
        @dev_fail($rc)
        return 0
    }
    0 -> $dev_res                       # nested disk reads set it
    ? @vm_has_result() == 1 { return @dev_result(@vm_result()) }
    return 0
}

# An image file changed or went away: drop its resident copy.
@drv_forget($dev: u8, $node: u16) {
    ? $vm_busy != 0 { return }
    ram imut $l: u16 = @loc($dev, $node)
    loop 0..DRV_SLOTS -> $s {
        ? $drv_len[$s] != 0 { ? $drv_src[$s] == $l { 0 -> $drv_len[$s] } }
    }
}

# The boot disk became device $d: point image locations at it.
@drv_rebase($d: u8) {
    loop 0..DEV_MAX -> $i {
        ? $dev_drv[$i] == D_EXT {
            ? @loc_dev($dev_src[$i]) == BOOTDEV {
                @loc($d, @loc_node($dev_src[$i])) -> $dev_src[$i]
            }
        }
    }
    loop 0..DRV_SLOTS -> $s {
        ? @loc_dev($drv_src[$s]) == BOOTDEV {
            @loc($d, @loc_node($drv_src[$s])) -> $drv_src[$s]
        }
    }
}
