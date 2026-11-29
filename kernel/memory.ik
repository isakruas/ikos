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
# SRAM map (atmega32/32a, RAM 0x0060..0x085F). Kernel state sits at 0x02F0,
# above the compiler statics (the build report's SRAM figure; `make check-sram`
# fails the build if they reach 0x02F0), and process stacks fill the band up to
# 0x07FF, leaving 0x0800..RAMEND for the scheduler/reset stack.
#
#   0x0060..0x02EF  compiler statics
#   0x02F0..0x0515  kernel state (cleared at boot)
#   0x0516..0x07FF  process stacks (746 B, no overlap with kernel state)
#   0x0800..RAMEND  scheduler / reset stack

# Process table, indexed by pid.
const PROC_STATE: u16 = 0x02F0   # u8 [NPROC]
const PROC_SP:    u16 = 0x02F4   # u16[NPROC]  saved stack pointer
const PROC_WAKE:  u16 = 0x02FC   # u16[NPROC]  wake tick while SLEEPING

# tree(): per-depth "is last child" flags, to draw the right connector column.
const TREE_LAST:  u16 = 0x0302   # u8[14]  -> 0x0302..0x030F

# Scheduler / clock.
const SCHED_SP:   u16 = 0x0310   # u16
const CUR_PROC:   u16 = 0x0312   # u8
const TICKS:      u16 = 0x0314   # u16

# Shell script variables a..z and lazy bus-init flag.
const VARS:       u16 = 0x0318   # u16[26]  -> 0x0318..0x034B
const SPI_READY:  u16 = 0x034C   # u8
const REDIRECT_MODE: u16 = 0x034D # u8 (0=none, 1=overwrite >, 2=append >>)
const CWD_LOC:    u16 = 0x034E   # u16  cwd as a packed (device,node) location

# Shell working memory.
const LINE_BUF:   u16 = 0x0350   # u8[64]  current input line  -> 0x0350..0x038F
const LINE_LEN:   u16 = 0x0390   # u8
# Redirection target (set by cmd_exec, must persist while the inner command runs
# -- so kept clear of NAME_BUF, which the inner cp/mv use at the same time).
const REDIRECT_DEV:  u16 = 0x0391 # u8
const REDIRECT_NODE: u16 = 0x0392 # u16  -> 0x0392..0x0393
const EXPAND:     u16 = 0x0398   # u8[80]  line after $var expansion  -> 0x0398..0x03E7

# Mount table (2 slots).
const MNT_USED:   u16 = 0x03E8   # u8 [2]
const MNT_DEV:    u16 = 0x03EA   # u8 [2]
const MNT_LOC:    u16 = 0x03EC   # u16[2]  -> 0x03EC..0x03EF

const SCRATCH:    u16 = 0x03F0   # u8[80]  script line / file working buffer  -> 0x03F0..0x043F
const NAME_BUF:   u16 = 0x0440   # u8[16]  parsed file name / path component  -> 0x0440..0x044F
const REPEAT_RUN: u16 = 0x0450   # u8[64]  `repeat` loop-body working copy   -> 0x0450..0x048F
const BG_FILE:    u16 = 0x0490   # u16[NPROC] (indexed by pid) -> 6 bytes     -> 0x0490..0x0495
const BG_SCRATCH: u16 = 0x0496   # u8[(NPROC-1) * 64] (indexed by pid-1) -> 128 bytes -> 0x0496..0x0515

# Cleared to zero at boot.
const BSS_BASE:   u16 = 0x02F0
const BSS_LEN:    u16 = 0x0226   # 0x02F0..0x0515

# Process stack tops (grow down). pid 0 (shell) gets the most. The three stacks
# tile 0x0516..0x07FF with no gaps and no overlap with the kernel state below.
const STK0_TOP:   u16 = 0x07FF   # 0x0670..0x07FF (400 B)
const STK1_TOP:   u16 = 0x066F   # 0x05D0..0x066F (160 B)
const STK2_TOP:   u16 = 0x05CF   # 0x0516..0x05CF (186 B)
const STK0_BOT:   u16 = 0x0670
const STK1_BOT:   u16 = 0x05D0
const STK2_BOT:   u16 = 0x0516

# Process states.
const ST_UNUSED:   u8 = 0
const ST_READY:    u8 = 1
const ST_RUNNING:  u8 = 2
const ST_SLEEPING: u8 = 3
const ST_ZOMBIE:   u8 = 4
