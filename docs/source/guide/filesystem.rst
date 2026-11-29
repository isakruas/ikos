=======================
Storage and mounting
=======================

The filesystem is a directory tree stored on a block device. ``mnt`` grafts one
device's tree onto a directory of another so paths can cross between them. The
on-disk layouts are in :doc:`/internals/memory`.

Devices
=======

A filesystem lives on a device of class ``blk`` (:doc:`drivers`):

=================================== ====================== ==========================
Device                              Driver                 Capacity
=================================== ====================== ==========================
the boot disk (``disk0``)           ``at24``, a 24Cxx      64 nodes, 256 B per file
the on-chip EEPROM                  ``ee``                 8 nodes, files up to 816 B
=================================== ====================== ==========================

The root filesystem ``/`` is the boot disk unless ``/etc/boot`` names another
device with ``fs``. The disk is prepared on the host (``make disks`` builds the
default one from ``disk/default.txt``) and holds ``/etc/boot`` and the
extension drivers in ``/drv``. Any other ``blk`` device can be declared and
mounted: a second 24Cxx (``dev d1 at24 i2c0 51``) or the on-chip EEPROM
(``dev ee0 ee``).

Files and directories
=====================

.. code-block:: text

   $ mkd docs
   $ new docs/readme
   $ say hi >> docs/readme
   $ cat docs/readme
   hi
   $ cp docs/readme /            # copy a file into a directory
   $ mv docs/readme /tmpdir      # move a node into a directory (may cross devices)
   $ rm docs                     # remove a node (a directory is removed recursively)

Names are at most **8 characters**. ``cp`` copies a file into a directory;
``mv`` moves any node into a directory; both work across devices. ``rm`` deletes
a file, or a directory and its whole subtree; ``rm <dir>/*`` wipes a directory's
contents but keeps the directory. ``fmt`` wipes a whole volume.

Mounting
========

``mnt <dev> <path>`` formats the device if it is blank, then makes its tree
appear at ``<path>``. ``umnt <path>`` detaches it.

.. code-block:: text

   $ dev add ee0 ee
   $ mkd ext
   $ mnt ee0 /ext       # the on-chip EEPROM now appears under /ext
   $ say data >> /ext/note
   $ cat /ext/note
   data
   $ umnt /ext          # /ext is an empty directory again
   $ mnt ee0 /ext       # remount: the data is still on the device
   $ cat /ext/note
   data

Data written through a mount point lives on the mounted device and persists
across ``umnt``/``mnt`` and across reflashing the firmware.
