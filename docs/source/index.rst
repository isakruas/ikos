=====================
ikOS Reference Manual
=====================

**ikOS** is a small multitasking kernel for 8-bit Atmel/Microchip **AVR**
microcontrollers, written in the **ik** language and built with the **ik8b**
toolchain. The kernel schedules processes, protects memory and stacks, and
keeps a table of devices; every access to hardware, the console included, goes
through a device driver. Drivers for the peripherals inside the
microcontroller (UART, I2C, SPI, GPIO, ADC, PWM, counters, comparator, external
interrupts, EEPROM) are built in. Drivers for chips outside it (sensors,
displays, memories) are bytecode images on the boot disk, an I2C EEPROM, loaded
on demand, so supporting a new chip needs no rebuild. At reset a power-on self
test reads ``/etc/boot`` from that disk, starts the declared devices and opens
an interactive shell with a small scripting language and a hierarchical
filesystem.

It targets the ``atmega32`` and ``atmega328p`` out of the box and fits in
32 KB of flash with a few hundred bytes of SRAM. Scheduling is **cooperative**:
each process runs until it yields, and a Timer0 tick drives ``up`` and timed
sleeps. ikOS is not a hard real-time OS — there is no preemption or priority
scheduling.

This manual is organised into three parts: a **user guide** (build it, drive the
shell, declare devices, write scripts, use storage), a **kernel internals**
section (boot and POST, scheduler, memory map, filesystem, device registry,
extension drivers), and a **reference** (the full
command set).

.. rubric:: Meet Iki

**Iki** is the ikOS mascot — an ant.

Why an ant? Ants are tiny, yet together they accomplish feats far beyond their
size: they carry many times their own weight, build, forage, and defend as one.
They manage it through cooperation and union — no ant is in charge; each does its
small part and yields to the colony. ikOS works the same way: a kernel small
enough to fit in 32 KB, where processes are scheduled *cooperatively*, each
yielding the CPU to the others so that, together, the little system does real
work. Small, collaborative, capable — that is Iki.

.. code-block:: text

        \   /
        (o o)
     ==(=======)==
        / | | \

.. rubric:: A first session

.. code-block:: text

   ikOS 0.1.0 Sauva GPL-3.0+
   /$ dev
   disk0 at24 blk i2c0 50
   i2c0 i2c bus
   uart0 uart chr 9600
   spi0 spi bus
   adc0 adc pin
   gpio gpio pin
   /$ dev add temp lm75 i2c0 48
   /$ io temp rd
   250
   /$ say hello >> motd
   /$ cat motd
   hello

.. toctree::
   :maxdepth: 2
   :caption: User guide

   guide/index

.. toctree::
   :maxdepth: 2
   :caption: Kernel internals

   internals/index

.. toctree::
   :maxdepth: 2
   :caption: Reference

   reference/index

.. toctree::
   :maxdepth: 1
   :caption: Appendix

   glossary

Indices and tables
==================

* :ref:`genindex`
* :ref:`search`
