===========
Memory maps
===========

This page covers both volatile memory (the SRAM layout the kernel lays out by
hand) and the on-disk format of the EEPROM filesystem.

SRAM startup
============

The AVR does **not** clear RAM on reset, so the compiler emits a small crt0-style
routine that zeroes the whole SRAM before ``@main`` runs. That makes a program
start from the same controlled state on real silicon as it does in the
simulator (whose RAM is already zero), so every global begins life at zero.

The SRAM map
============

``kernel/memory.ik`` lays out SRAM by hand, with one ``? target == ...`` block
per part. Both parts have 2 KB; the ATmega328P map is the ATmega32 map moved
``0xA0`` higher, because its RAM starts at ``0x0100`` instead of ``0x0060``.

======================= ======================= ======================================
ATmega32                ATmega328P              Contents
======================= ======================= ======================================
``0x0060..0x031F``      ``0x0100..0x03BF``      compiler statics
``0x0320..0x0545``      ``0x03C0..0x05E5``      kernel state (zeroed at boot,
                                                ``BSS_LEN = 0x0226``)
``0x0546..0x082F``      ``0x05E6..0x08CF``      process stacks
``0x0830..0x085F``      ``0x08D0..0x08FF``      scheduler / reset stack (48 B)
======================= ======================= ======================================

Everything below ``BSS_BASE`` belongs to the compiler: file-scope variables
(the device table, the extension-driver cache and interpreter state, the pin
records) and string literals that live in SRAM. ``make build`` runs
``tools/check_sram.py`` on the compiler report and fails if those statics
reach the target's ``BSS_BASE``; the current kernel ends them at ``0x02F6`` on
the ATmega32 and ``0x0396`` on the ATmega328P, 41 bytes below.

Kernel state
============

The kernel data region holds, in order: the process table (state, saved SP, and
wake tick per pid), the ``ls`` tree renderer's per-depth connector flags, the
scheduler's saved SP / current-pid / tick counter, the 26 script variables and
the redirection flags, the shell's line and expansion buffers, the two-slot
mount table, the script/working scratch buffers, and the per-pid
background-job state. Addresses below are for the ATmega32 (add ``0xA0`` for
the ATmega328P).

============== =========== ===================================================
Symbol         Address     Role
============== =========== ===================================================
``PROC_STATE`` ``0x0320``  per-pid state byte
``PROC_SP``    ``0x0324``  per-pid saved stack pointer
``PROC_WAKE``  ``0x032C``  per-pid wake tick while sleeping
``TICKS``      ``0x0344``  tick counter from the Timer0 ISR (``up``)
``VARS``       ``0x0348``  the 26 script variables ``a``–``z``
``CWD_LOC``    ``0x037E``  working directory as a packed ``(device, node)``
``LINE_BUF``   ``0x0380``  current input line (64 bytes)
``EXPAND``     ``0x03C8``  line after ``$var`` expansion (80 bytes)
``MNT_*``      ``0x0418``  two-slot mount table (used / device / mountpoint)
``SCRATCH``    ``0x0420``  script-line / file working buffer
``BG_FILE``    ``0x04C0``  per-pid background script location
============== =========== ===================================================

Process stacks
==============

Each process gets a fixed stack that grows downward; pid 0 (the shell, which
also runs the boot) gets the most room. ``make test`` measures the deepest
shell chain (``tests/13_stack.rhai``).

========= ===================== ===================== ==========
Process   Top (ATmega32)        Top (ATmega328P)      Size
========= ===================== ===================== ==========
pid 0     ``0x082F``            ``0x08CF``            400 B
pid 1     ``0x069F``            ``0x073F``            160 B
pid 2     ``0x05FF``            ``0x069F``            186 B
========= ===================== ===================== ==========

The filesystem layouts
======================

A filesystem lives on a ``blk`` device. Every layout starts with the node
table; a **node** is 16 bytes:

=========== ====================================================
Bytes       Field
=========== ====================================================
``[0]``     type (0 free, 1 file, 2 dir)
``[1]``     parent node index
``[2..3]``  length (u16)
``[4..11]`` name (8 bytes, NUL-padded)
``[12]``    first cluster (``0xFF`` = empty file)
=========== ====================================================

A 24Cxx (``at24``, the boot disk) uses 64 nodes and a fixed 256-byte slot per
node from byte 1024.

The on-chip EEPROM (``ee``) uses a FAT-style allocator so a file grows to
whatever space is free: the node table, then one next-pointer byte per cluster
(``0xFF`` free, ``0xFE`` end of chain), then the data clusters. The last 16
bytes are the setup area (:doc:`boot`).

=================== ====================================================
Range (in device)   Contents
=================== ====================================================
``0x000..0x07F``    node table (8 nodes × 16 B)
``0x080..0x0B2``    FAT (51 cluster pointers)
``0x0B4..0x3E3``    data (51 clusters × 16 B), files up to 816 B
``0x3F0..0x3FF``    setup area, not part of the device
=================== ====================================================

A packed location
=================

A filesystem location is a 16-bit value ``device * 256 + node``. ``CWD_LOC`` and
the mount table store locations this way, so a path can name a node on any
device and crossing a mount point is just following the location to a different
device. The helpers ``@loc``, ``@loc_dev``, and ``@loc_node`` pack and unpack
them.
