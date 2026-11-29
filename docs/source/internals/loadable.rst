==================
Extension drivers
==================

``kernel/driver.ik`` runs the drivers of chips outside the microcontroller
without making them part of the flash image. A driver is a small bytecode
program (an *IKD image*) stored as ``/drv/<name>`` on the boot disk; the kernel
reads it into SRAM when a device that uses it is accessed and runs it in an
interpreter that checks every stack, data, jump and pin access. A broken or
hostile image can only fault its own operation. Images reach hardware only
through system calls into the built-in drivers.

Attaching and loading
=====================

When ``/etc/boot`` (or ``dev add``) declares a device with a driver that is
not built in, the kernel looks the image up in ``/drv`` on the boot disk,
records its location and the volume identifier of that disk in the device
table, and runs the image's ``init`` operation.

Images are cached in ``DRV_SLOTS`` (2) code slots of ``DRV_CODE`` (128) bytes.
Before an operation runs, ``@drv_attach`` checks that a slot holds the device's
image and that the copy is fresh: the volume identifier still matches, the
node is still a file and its CRC byte is unchanged. Otherwise the image is read
again into a free slot or the least recently used one. Several devices can
share one image; each device has its own ``DEV_DATA`` (8) private data bytes in
the device table, so a resident image keeps no per-device state.

A device whose image is missing, malformed or recorded on another volume (the
EEPROM was swapped) fails with error 17. An image is rejected when:

* the file is not longer than the 12-byte header;
* the magic is not ``IKD`` or the version is not 1;
* the code length is 0, above ``DRV_CODE``, or does not match the file length;
* the declared data size is above ``DEV_DATA``;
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
10         private data bytes per device (0..8)
11         flags: bit 0 results are signed; bits 4..6 device class (0 = ``val``)
12..       code
========== ====================================================================

Resident state
==============

The cache and the interpreter state are file-scope variables, so the compiler
allocates them with its other statics (see :doc:`memory`).

=================== ======================= ===================================
Variable            Size                    Role
=================== ======================= ===================================
``$drv_code``       ``DRV_SLOTS`` × 128 B   code per slot
``$drv_entry``      ``DRV_SLOTS`` × 4 B     entry offsets per slot
``$drv_len``        ``DRV_SLOTS`` B         code length; 0 marks a free slot
``$drv_age``        ``DRV_SLOTS`` B         LRU stamp from ``$drv_clock``
``$drv_hflags``     ``DRV_SLOTS`` B         header flags (sign, class)
``$drv_src``        ``DRV_SLOTS`` × 2 B     location of the image file
``$drv_vol``        ``DRV_SLOTS`` × 2 B     volume identifier at load time
``$drv_crc``        ``DRV_SLOTS`` B         CRC byte of the image
``$vm_stk``         12 words                operand stack
``$vm_rstk``        6 B                     return stack (code offsets)
=================== ======================= ===================================

The interpreter
===============

The machine has a 16-bit operand stack, a return stack, the device's private
data bytes, its address and parameter, and two call arguments ``a`` and ``b``. An op starts at its entry offset with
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
0x25    ``ldc``   off       ``i`` → code byte at ``off + i`` (constant tables)
0x30    ``sys``   n         system call ``n``
======= ========= ========= ===================================================

System calls
============

=== ========== ================= ==============================================
n   Name       Stack             Effect
=== ========== ================= ==============================================
0   ``start``  → ``st``          TWI start / repeated start; push the status
1   ``stop``                     TWI stop
2   ``tx``     ``v`` → ``st``    TWI write; push ``TWSR & 0xF8``
3   ``rxa``    → ``v``           TWI read with ACK
4   ``rxn``    → ``v``           TWI read with NACK
5   ``spi``    ``v`` → ``v``     SPI transfer (needs an ``spi`` device)
6   ``pin``    ``p`` → ``v``     read pin ``p``
7   ``setp``   ``p v`` →         drive pin ``p`` (makes it an output)
8   ``sleep``  ``t`` →           sleep ``t`` ticks, yielding (ends an open
                                 TWI transaction first)
9   ``putc``   ``c`` →           print a character
10  ``putu``   ``v`` →           print unsigned decimal
11  ``putx``   ``v`` →           print hexadecimal
12  ``puti``   ``v`` →           print signed decimal
13  ``adc``    ``ch`` → ``v``    10-bit conversion (needs an ``adc`` device)
14  ``ticks``  → ``t``           scheduler ticks since boot
15  ``fail``                     end the op with error 11
16  ``mode``   ``p m`` →         pin mode: 0 input, 1 input with pull-up, 2 output
17  ``addr``   → ``a``           the device's address (first number of its line)
18  ``par``    → ``p``           the device's parameter
19  ``claim``  ``p`` →           reserve pin ``p`` for this device
20  ``pwm``    ``ch v`` →        set PWM channel ``ch`` to duty ``v``
21  ``badarg``                   end the op with error 15
=== ========== ================= ==============================================

Output goes through ``@putc``, so a driver's output follows ``>`` / ``>>``
redirection. Pin calls fault with 6 on a pin the part does not have, a pin a
built-in device holds (USART, TWI, SPI, a PWM output) or a pin another
extension device has claimed. Claims are released when the device is removed
or its ``init`` fails.

Faults
======

A fault stops the op; the shell prints ``!`` and the code.

==== ==========================================================================
Code Cause
==== ==========================================================================
1    operand stack overflow
2    operand stack underflow
3    unknown opcode or system call
4    instruction fetch, jump or ``ldc`` outside the code
5    instruction budget exhausted
6    pin, peripheral or bus not available to the driver
7    division by zero
8    return stack overflow
9    data index out of range
10   another process is inside a driver
11   the driver reported a device error (``sys fail``)
12   TWI bus timeout
15   argument out of range (``sys badarg``)
==== ==========================================================================
