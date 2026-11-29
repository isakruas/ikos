================
Loadable drivers
================

``kernel/driver.ik`` lets the kernel use peripheral drivers that are not part of
the flash image. A driver is a small bytecode program (an *IKD image*) stored
as a file on a volume; the kernel reads it into SRAM the first time it is
needed and runs it in an interpreter that checks every access. The flash image
carries only the loader and the interpreter, so supporting another chip on the
bus means writing a file, not rebuilding and reflashing the kernel.

Lookup and loading
==================

A driver named ``<name>`` is the file ``drv/<name>`` at the root of a volume.
The loader looks on the external I2C EEPROM (device 2) first and on the
internal root volume (device 0) second. The lookup walks the volume's own tree
starting at its root node, so the external volume does not have to be mounted.

``@drv_load`` returns the slot of a resident driver directly. Otherwise it
validates the file, picks a slot (a free one, else the least recently used),
copies the code into it, checks the CRC, zeroes the slot's data bytes, and
runs the driver's ``init`` op if it has one. A rejected image, or an ``init``
that faults, leaves the slot free.

An image is rejected when any of the following holds:

* the file is not longer than the 12-byte header;
* the magic is not ``IKD`` or the version is not 1;
* the code length is 0, above ``DRV_CODE`` (128), or does not match the file
  length;
* the declared data size is above ``DRV_DATA`` (8);
* an entry offset is neither ``0xFF`` nor inside the code;
* the CRC-8 of the code does not match the header.

Image format
============

All multi-byte values are little-endian.

========== ====================================================================
Offset     Contents
========== ====================================================================
0..3       ``'I' 'K' 'D'`` and the format version, 1
4          code length in bytes (1..128)
5          CRC-8 of the code (``std/crc`` ``@crc8``: reflected polynomial
           ``0x8C``, initial value 0)
6..9       entry offsets of ops 0..3 (``init``, ``rd``, ``wr``, ``ctl``);
           ``0xFF`` marks an op the driver does not provide
10         data bytes the driver uses (0..8)
11         reserved, 0
12..       code
========== ====================================================================

Resident state
==============

The cache and the interpreter state are file-scope variables, so the compiler
allocates them with its other statics (see :doc:`memory`).

=================== ======================= ===================================
Variable            Size                    Role
=================== ======================= ===================================
``$drv_name``       ``DRV_SLOTS`` × 8 B     driver name per slot
``$drv_code``       ``DRV_SLOTS`` × 128 B   code per slot
``$drv_data``       ``DRV_SLOTS`` × 8 B     data bytes per slot
``$drv_entry``      ``DRV_SLOTS`` × 4 B     entry offsets per slot
``$drv_len``        ``DRV_SLOTS`` B         code length; 0 marks a free slot
``$drv_age``        ``DRV_SLOTS`` B         LRU stamp from ``$drv_clock``
``$vm_stk``         12 words                operand stack
``$vm_rstk``        6 B                     return stack (code offsets)
=================== ======================= ===================================

``DRV_SLOTS`` is 2. A slot's data bytes persist across calls while the driver
stays resident and are zeroed when it is loaded again.

The interpreter
===============

The machine has a 16-bit operand stack, a return stack, the slot's data bytes
and two call arguments ``a`` and ``b``. An op starts at its entry offset with
both stacks empty and ends at ``end``, or at ``ret`` with an empty return
stack. If a value is left on the operand stack, the top one is the op's result.

Each op may execute at most ``VM_BUDGET`` (20000) instructions. Only one op
runs at a time; a second process calling into a driver while another one is
sleeping inside a driver gets fault 10.

Instruction set
===============

Operands follow the opcode byte. Code offsets are one byte, which is why code
is limited to 128 bytes per image (and 255 by the format).

======= ========= ========= ===================================================
Opcode  Mnemonic  Operand   Effect
======= ========= ========= ===================================================
0x00    ``end``             finish the op
0x01    ``lit``   u8        push the operand
0x02    ``lit16`` u16       push the operand
0x03    ``arga``            push argument ``a``
0x04    ``argb``            push argument ``b``
0x05    ``ld``    n         push data byte ``n``
0x06    ``st``    n         pop ``v``; data byte ``n`` = ``v & 0xFF``
0x07    ``dup``             ``x`` → ``x x``
0x08    ``drop``            ``x`` →
0x09    ``swap``            ``x y`` → ``y x``
0x0A    ``over``            ``x y`` → ``x y x``
0x10    ``add``             ``x y`` → ``x + y`` (mod 2\ :sup:`16`)
0x11    ``sub``             ``x y`` → ``x - y``
0x12    ``mul``             ``x y`` → ``x * y``
0x13    ``div``             ``x y`` → ``x / y``, unsigned; ``y = 0`` faults
0x14    ``mod``             ``x y`` → ``x mod y``, unsigned; ``y = 0`` faults
0x15    ``and``             bitwise and
0x16    ``or``              bitwise or
0x17    ``xor``             bitwise exclusive or
0x18    ``shl``             ``x y`` → ``x << (y & 15)``
0x19    ``shr``             ``x y`` → ``x >> (y & 15)``, logical
0x1A    ``not``             ``x`` → ``~x``
0x1B    ``eq``              ``x y`` → 1 if ``x == y`` else 0
0x1C    ``lt``              ``x y`` → 1 if ``x < y`` (unsigned) else 0
0x1D    ``gt``              ``x y`` → 1 if ``x > y`` (unsigned) else 0
0x1E    ``sex``             sign-extend the low byte of ``x``
0x20    ``jmp``   off       jump
0x21    ``jz``    off       pop; jump if 0
0x22    ``jnz``   off       pop; jump if not 0
0x23    ``call``  off       push the return offset on the return stack; jump
0x24    ``ret``             return; with an empty return stack, finish the op
0x30    ``sys``   n         system call ``n``
======= ========= ========= ===================================================

System calls
============

=== ========= ================= ===============================================
n   Name      Stack             Effect
=== ========= ================= ===============================================
0   ``start``                   TWI (repeated) start; initialises the TWI first
1   ``stop``                    TWI stop
2   ``tx``    ``v`` → ``st``    TWI write; push ``TWSR & 0xF8``
3   ``rxa``   → ``v``           TWI read with ACK
4   ``rxn``   → ``v``           TWI read with NACK
5   ``spi``   ``v`` → ``v``     SPI master transfer (SPI initialised on first use)
6   ``in``    ``addr`` → ``v``  read an I/O register
7   ``out``   ``addr v`` →      write an I/O register
8   ``sleep`` ``t`` →           sleep ``t`` ticks, yielding to other processes
9   ``putc``  ``c`` →           print a character
10  ``putu``  ``v`` →           print unsigned decimal
11  ``putx``  ``v`` →           print hexadecimal
12  ``puti``  ``v`` →           print signed decimal
13  ``adc``   ``ch`` → ``v``    10-bit conversion on channel ``ch & 7``
14  ``ticks`` → ``t``           scheduler ticks since boot
=== ========= ================= ===============================================

Output goes through ``@putc``, so a driver's output follows ``>`` / ``>>``
redirection. ``in`` and ``out`` accept data-space addresses from ``0x20`` up to
``0x5C`` on the ATmega32 and ``0xFF`` on the ATmega328p, excluding ``SPL``,
``SPH`` and ``SREG`` (``0x5D``..``0x5F``); SRAM is never reachable. The IDE
simulator does not model ``TWSR`` status codes, so drivers tested there cannot
rely on the value ``tx`` returns.

Faults
======

A fault stops the op; the shell prints ``!`` and the code.

==== ==========================================================================
Code Cause
==== ==========================================================================
1    operand stack overflow
2    operand stack underflow
3    unknown opcode or system call
4    instruction fetch or jump outside the code
5    instruction budget exhausted
6    I/O address outside the driver window
7    division by zero
8    return stack overflow
9    data index out of range
10   another process is inside a driver
==== ==========================================================================
