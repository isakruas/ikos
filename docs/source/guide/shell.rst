=========
The shell
=========

On reset the kernel runs the power-on self test: it finds the boot disk,
reads ``/etc/boot``, starts every declared device and binds the console
(:doc:`drivers`). Then it prints a banner and starts the shell on the console
device:

.. code-block:: text

   ikOS 0.1.0 Sauva GPL-3.0+
   /$

If a check fails, the boot stops with a single ``POST E<n> ...`` line instead.

The shell is process 0. It reads a line, runs it, and prints the prompt again.
While waiting for input it yields the CPU so other processes run (see
:doc:`processes`). A ``run <path>`` line in ``/etc/boot`` runs a script before
the first prompt, which is where you customise startup. The full command set is
in :doc:`/reference/index`.

Line editing
============

Input is line-buffered. A line is submitted on carriage return; backspace
deletes the last character. Lines are at most 62 characters. The prompt shows
the working directory followed by ``$``.

The filesystem
==============

Files live in a directory tree. The disk starts empty — you create everything.
Path arguments may be relative or absolute and accept ``.`` and ``..``.

.. code-block:: text

   $ mkd etc
   $ cd etc
   $ pwd
   /etc
   $ new motd
   $ cd /
   $ ls
   /
   `-- etc/
       `-- motd

``ls`` lists a directory and everything under it as a tree; directories show a
trailing ``/``.

Writing files: redirection
===========================

There is no ``append`` command. A command's output is written to a file with
redirection — ``>`` truncates and writes, ``>>`` appends. The target file is
created if it does not exist, anywhere in the tree (including on a mounted
volume):

.. code-block:: text

   $ say hello >> motd      # create/append
   $ cat motd
   hello
   $ say world > motd       # overwrite
   $ cat motd
   world

Tree connectors
===============

``ls`` draws the same connectors as the Unix ``tree`` command (ASCII charset):

.. code-block:: text

   |--      a child with siblings below it
   `--      the last child
   |        continue an ancestor column
   (blank)  close an ancestor column

Hardware from the shell
=======================

Hardware is reached through devices with ``io <dev> <op> [a] [b]``:

.. code-block:: text

   $ dev                  # the declared devices
   $ io gpio ctl 2 8      # PB0 = output
   $ io gpio wr 8 1       # drive PB0 high
   $ io spi0 rd 0x41      # SPI exchange of 0x41, prints the byte read back
   $ io i2c0 wr 0x50 10   # write 0x0A to the I2C chip at 0x50
   $ io i2c0 rd 0x50      # read one byte from it
   $ io adc0 rd 0         # 10-bit conversion on ADC channel 0 (0..1023)

Raw memory is available with ``peek``/``poke`` (hexadecimal address and byte).
Hex output is upper-case and unpadded.
