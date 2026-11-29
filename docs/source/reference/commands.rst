=================
Command reference
=================

Every shell command, grouped by area. Path arguments may be relative or
absolute and accept ``.`` and ``..``; paths cross mount points transparently.
Names are at most 8 characters (longer names are truncated); input lines are at
most 62 characters. Hexadecimal output is upper-case and unpadded. On any error
a command prints ``?``.

Command names are short on purpose. The full set, by area:

* **System / process:** ``ps`` ``up`` ``slp`` ``cls`` ``say`` ``kill``
* **Filesystem:** ``pwd`` ``cd`` ``ls`` ``mkd`` ``new`` ``cat`` ``rm`` ``cp``
  ``mv`` ``fmt`` ``mnt`` ``umnt`` (plus ``>`` / ``>>`` redirection)
* **Memory:** ``peek`` ``poke``
* **Devices:** ``dev`` ``io`` ``con`` ``setup`` ``drv`` ``hex``
* **Scripting:** ``set`` ``if`` ``rep`` ``run``

System and process
==================

``ps``
   One line per live process: its pid and a state letter (``R`` ready,
   ``X`` running, ``S`` sleeping).

``up``
   Print ``T:`` followed by the Timer0 tick count since boot.

``slp <ticks>``
   Put the current (shell) process to sleep for ``<ticks>`` timer ticks,
   yielding the CPU to other processes meanwhile. See
   :doc:`/reference/config` for the tick period.

``cls``
   Clear the screen (emits the ANSI clear/home escape).

``say <text>``
   Print ``<text>`` followed by a newline, expanding ``$var`` references first.
   This is the kernel's "echo": it is the command you redirect into files to
   build scripts, e.g. ``say io gpio wr 8 1 >> blink``.

``kill <pid>``
   Stop process ``<pid>``. Out-of-range pids are rejected.

Filesystem
==========

``pwd``
   Print the working directory.

``cd [path]``
   Change directory; ``cd`` with no argument returns to the root.

``ls [path]``
   List a directory and everything under it as a tree, with Unix-style ASCII
   branch connectors. The working directory is used by default.

``mkd <name>`` / ``new <name>``
   Make a directory / create an empty file.

``cat <path>``
   Print a file's contents.

``rm <path>``
   Delete a node. A non-empty directory is removed recursively (its whole
   subtree). The wildcard forms ``rm <dir>/*`` (and ``rm /*``) wipe a
   directory's contents but keep the directory itself.

``cp <file> <dir>`` / ``mv <node> <dir>``
   Copy a file into a directory / move a node into a directory. Both may cross
   between devices (a cross-device move copies then deletes).

``fmt <dev>``
   Wipe the filesystem on ``blk`` device ``<dev>`` and create an empty root.
   Formatting the root device also resets the working directory (and removes
   ``/etc/boot`` and ``/drv`` with everything else).

``mnt <dev> <path>`` / ``umnt <path>``
   Show the filesystem of ``blk`` device ``<dev>`` at directory ``<path>``,
   formatting it if it holds none / detach it. The root device cannot be
   mounted elsewhere.

``<cmd> > <path>`` / ``<cmd> >> <path>`` / ``<cmd> >@<dev>``
   Redirect a command's output to a file — ``>`` overwrites (truncates first),
   ``>>`` appends; the file is created if missing, on the resolved device.
   ``>@<dev>`` writes each byte to a device with ``wr`` (an LCD, the UART).

Memory
======

``peek <addr>``
   Read and print one byte at a data-space address (hexadecimal). Works on any
   register or SRAM byte.

``poke <addr> <val>``
   Write the byte ``<val>`` to ``<addr>``. Device registers are owned by their
   drivers; use ``io`` for hardware.

Devices
=======

See :doc:`/guide/drivers` for the drivers and their operations and
:doc:`/internals/loadable` for extension images.

``dev``
   List the devices: name, driver, class, then the bus and address and the
   parameter where set, and ``off`` for an optional device that did not start.

``dev add <name> <driver> [<bus>] [n1] [n2] [n3] [opt]``
   Declare and start a device, as a ``dev`` line of ``/etc/boot``. On failure
   it prints the POST code the line would give (``E5``, ``E6 11``, ...).

``dev rm <name>``
   Remove a device that nothing depends on (not the console, the boot disk, a
   mounted device or a bus with devices on it), releasing its peripheral and
   pins.

``io <dev> <op> [a] [b]``
   Run operation ``<op>`` of device ``<dev>``: ``init``, ``rd``, ``wr``,
   ``ctl``, ``lock`` or ``unlock`` (the first letter is enough). ``a`` and
   ``b`` default to 0 and are decimal expressions as in ``set``, or hexadecimal
   with a ``0x`` prefix. A value the operation returns is printed, signed for
   drivers that say so. An error prints ``!<code>``.

``con`` / ``con <dev>``
   Print the console device / move the console to ``chr`` device ``<dev>``.

``setup``
   Print the setup area: boot disk address (hex), POST line UBRR and the
   result of the last boot (0, or the POST code).

``setup boot <hex>`` / ``setup ubrr <n>``
   Change the boot disk address / the POST line UBRR, from the next boot.

``drv``
   List the built-in drivers (``<name> -``) and the extension images in
   ``/drv`` on the boot disk (``<name> <bytes>``, followed by ``*`` when resident).

``hex <path> <hh..>``
   Append the bytes given as hexadecimal pairs to a file, creating it if
   missing. Spaces between pairs are optional. The payload is checked before
   the file is touched. This is how driver images are installed over the
   console.

Scripting
=========

``set <a-z> <expr>``
   Assign a variable. ``<expr>`` mixes literals and ``$var`` with ``+ - * /``,
   evaluated left to right (no precedence).

``if <a> <op> <b> <cmd>``
   Run ``<cmd>`` if the comparison holds. ``<op>`` is one of ``eq ne lt le gt
   ge`` (chosen so it never clashes with ``>`` / ``<`` redirection).

``rep <n> <cmd>``
   Run ``<cmd>`` ``n`` times (capped at 1000).

``run <path> [&]``
   Run a file as a script, one command per line. ``&`` runs it as a background
   process so the shell stays responsive. A ``run <path>`` line in
   ``/etc/boot`` runs a script before the first prompt (see
   :doc:`/reference/examples`).

See :doc:`/guide/scripting` for the expression language and limits, and
:doc:`/reference/examples` for worked shell and integration examples.
