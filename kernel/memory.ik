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
# SRAM map (atmega32/32a, RAM 0x0060..0x085F). Kernel state sits at 0x0320,
# above the compiler statics (the build report's SRAM figure; `make build`
# fails the build if they reach 0x0320), and process stacks fill the band up to
# 0x082F, leaving 0x0830..RAMEND for the scheduler/reset stack.
#
#   0x0060..0x031F  compiler statics
#   0x0320..0x0545  kernel state (cleared at boot)
#   0x0546..0x082F  process stacks (746 B, no overlap with kernel state)
#   0x0830..RAMEND  scheduler / reset stack (48 B; the scheduler and the
#                   interrupts taken while it idles use under 16 B)

# Process table, indexed by pid.
const PROC_STATE: u16 = 0x0320   # u8 [NPROC]
const PROC_SP:    u16 = 0x0324   # u16[NPROC]  saved stack pointer
const PROC_WAKE:  u16 = 0x032C   # u16[NPROC]  wake tick while SLEEPING

# tree(): per-depth "is last child" flags, to draw the right connector column.
const TREE_LAST:  u16 = 0x0332   # u8[14]  -> 0x0332..0x033F

# Scheduler / clock.
const SCHED_SP:   u16 = 0x0340   # u16
const CUR_PROC:   u16 = 0x0342   # u8
const TICKS:      u16 = 0x0344   # u16

# Shell script variables a..z and lazy bus-init flag.
const VARS:       u16 = 0x0348   # u16[26]  -> 0x0348..0x037B
const SPI_READY:  u16 = 0x037C   # u8
const REDIRECT_MODE: u16 = 0x037D # u8 (0=none, 1=overwrite >, 2=append >>)
const CWD_LOC:    u16 = 0x037E   # u16  cwd as a packed (device,node) location

# Shell working memory.
const LINE_BUF:   u16 = 0x0380   # u8[64]  current input line  -> 0x0380..0x03BF
const LINE_LEN:   u16 = 0x03C0   # u8
# Redirection target (set by cmd_exec, must persist while the inner command runs
# -- so kept clear of NAME_BUF, which the inner cp/mv use at the same time).
const REDIRECT_DEV:  u16 = 0x03C1 # u8
const REDIRECT_NODE: u16 = 0x03C2 # u16  -> 0x03C2..0x03C3
const EXPAND:     u16 = 0x03C8   # u8[80]  line after $var expansion  -> 0x03C8..0x0417

# Mount table (2 slots).
const MNT_USED:   u16 = 0x0418   # u8 [2]
const MNT_DEV:    u16 = 0x041A   # u8 [2]
const MNT_LOC:    u16 = 0x041C   # u16[2]  -> 0x041C..0x041F

const SCRATCH:    u16 = 0x0420   # u8[80]  script line / file working buffer  -> 0x0420..0x046F
const NAME_BUF:   u16 = 0x0470   # u8[16]  parsed file name / path component  -> 0x0470..0x047F
const REPEAT_RUN: u16 = 0x0480   # u8[64]  `repeat` loop-body working copy   -> 0x0480..0x04BF
const BG_FILE:    u16 = 0x04C0   # u16[NPROC] (indexed by pid) -> 6 bytes     -> 0x04C0..0x04C5
const BG_SCRATCH: u16 = 0x04C6   # u8[(NPROC-1) * 64] (indexed by pid-1) -> 128 bytes -> 0x04C6..0x0545

# Cleared to zero at boot.
const BSS_BASE:   u16 = 0x0320
const BSS_LEN:    u16 = 0x0226   # 0x0320..0x0545

# Process stack tops (grow down). pid 0 (shell) gets the most. The three stacks
# tile 0x0546..0x082F with no gaps and no overlap with the kernel state below.
const STK0_TOP:   u16 = 0x082F   # 0x06A0..0x082F (400 B)
const STK1_TOP:   u16 = 0x069F   # 0x0600..0x069F (160 B)
const STK2_TOP:   u16 = 0x05FF   # 0x0546..0x05FF (186 B)
const STK0_BOT:   u16 = 0x06A0
const STK1_BOT:   u16 = 0x0600
const STK2_BOT:   u16 = 0x0546

# Process states.
const ST_UNUSED:   u8 = 0
const ST_READY:    u8 = 1
const ST_RUNNING:  u8 = 2
const ST_SLEEPING: u8 = 3
const ST_ZOMBIE:   u8 = 4
