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
# Command interpreter: parse one line and run it. Also runs script files.

@_streq($a: ptr ram u8, $b: str ram) -> u8 {
    ram mut $i: u16 = 0
    loop * {
        ram imut $ca: u8 = *($a + $i)
        ram imut $cb: u8 = *($b + $i)
        ? $ca != $cb { return 0 }
        ? $ca == 0 { return 1 }
        $i + 1 -> $i
    }
    return 0
}

@_split($line: u16) -> u16 {
    ram ptr u8 $p = $line
    loop 0..63 -> $i {
        ram imut $c: u8 = *($p + $i)
        ? $c == 0 { return 0 }
        ? $c == 32 {
            0 -> *($p + $i)
            return $line + $i + 1
        }
    }
    return 0
}

# Value of the hex digit $c, or 16 if it is not one.
@_hexdig($c: u8) -> u8 {
    ? $c >= 48 { ? $c <= 57 { return $c - 48 } }
    ram imut $cl: u8 = $c | 32
    ? $cl >= 97 { ? $cl <= 102 { return $cl - 87 } }
    return 16
}

@_hex16($p: ptr ram u8) -> u16 {
    ram mut $v: u16 = 0
    ram mut $i: u16 = 0
    ? *$p == 48 {
        ? *($p + 1) == 120 { 2 -> $i }
    }
    loop * {
        ram imut $d: u8 = @_hexdig(*($p + $i))
        ? $d == 16 { return $v }
        $v * 16 + $d -> $v
        $i + 1 -> $i
    }
    return $v
}

@_copy($src: u16, $dst: u16) {
    ram ptr u8 $s = $src
    ram ptr u8 $d = $dst
    loop 0..63 -> $i {
        ram imut $c: u8 = *($s + $i)
        $c -> *($d + $i)
        ? $c == 0 { return }
    }
    0 -> *($d + 63)
}

@_cwd() -> u16 {
    ram ptr u16 $cw = CWD_LOC
    return *$cw
}

# Append a NUL-terminated string to file $node on the root device, byte by byte.
@_append_str($node: u16, $s: str ram) {
    ram ptr u8 $p = $s
    ram mut $i: u16 = 0
    loop * {
        ram imut $c: u8 = *($p + $i)
        ? $c == 0 { return }
        @fs_append_byte(DEV_ROOT, $node, $c)
        $i + 1 -> $i
    }
}

# Create the /init boot script with a default line if it is missing. The shell
# runs /init at every start, so editing it on the EEPROM customises the startup
# output and can run any commands. Each line is run through the script runner.
@_seed_init() {
    ? @fs_resolve("init", 0) != 0xFFFF { return }
    ram imut $n: u16 = @fs_mknode(DEV_ROOT, 0, "init", FS_FILE)
    ? $n == 0xFFFF { return }
    #@_append_str($n, "say ls cd pwd cat mkd new rm cp mv run fmt mnt umnt\n")
    #@_append_str($n, "say ps say peek poke kill spi i2c adc set if rep up cls\n")
}

@cmd_ps($arg: u16) {
    ram ptr u8 $st = PROC_STATE
    loop 0..NPROC -> $i {
        ram imut $s: u8 = *($st + $i)
        ? $s != ST_UNUSED {
            @putc($i + 48)
            @putc(32)
            ram mut $c: u8 = 63
            ? $s == ST_READY { 82 -> $c }
            ? $s == ST_RUNNING { 88 -> $c }
            ? $s == ST_SLEEPING { 83 -> $c }
            @putc($c)
            @putc(32)
            @put_u16(@stk_free($i & 0xFF))
            @nl()
        }
    }
}

@cmd_uptime($arg: u16) {
    @putm(MSG_T)
    @put_u16(@uptime())
    @nl()
}

@cmd_clear($arg: u16) { @putm(MSG_CLS) }

@cmd_say($arg: u16) {
    ? $arg != 0 {
        ram ptr u8 $a = $arg
        @puts($a)
    }
    @nl()
}

# --- filesystem ---
@_pname($dev: u8, $n: u16) {
    loop 0..FS_NAMELEN -> $j {
        ram imut $c: u8 = @fs_name_byte($dev, $n, $j)
        ? $c != 0 { @putc($c) }
    }
}

# Path components are walked upwards with parent pointers, stepping from the
# root of a mounted volume to its mountpoint; no recursion.
# Next location up the displayed path from $loc, or 0xFFFF at the root.
@_pwd_up($loc: u16) -> u16 {
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $node: u16 = @loc_node($loc)
    ? $node == 0 {
        ? $dev == 0 { return 0xFFFF }
        return @mount_mp_of($dev)
    }
    return @loc($dev, @fs_parent($dev, $node))
}
# The $k-th named component above $loc (1 = the nearest), 0xFFFF if none.
@_pwd_nth($loc: u16, $k: u16) -> u16 {
    ram mut $x: u16 = $loc
    ram mut $n: u16 = 0
    loop 0..64 -> $guard {
        ? $x == 0xFFFF { return 0xFFFF }
        ? @loc_node($x) != 0 {
            $n + 1 -> $n
            ? $n == $k { return $x }
        }
        @_pwd_up($x) -> $x
    }
    return 0xFFFF
}
@_pwd($loc: u16) {
    ram mut $depth: u16 = 0
    loop 1..65 -> $k {
        ? @_pwd_nth($loc, $k) == 0xFFFF { 65 -> $k } : { $k -> $depth }
    }
    loop 0..$depth -> $i {
        ram imut $x: u16 = @_pwd_nth($loc, $depth - $i)
        @putc(47)
        @_pname(@loc_dev($x), @loc_node($x))
    }
}
@cmd_pwd($arg: u16) {
    ? @_cwd() == 0 { @putc(47) } : { @_pwd(@_cwd()) }
    @nl()
}

@cmd_cd($arg: u16) {
    ram ptr u16 $cw = CWD_LOC
    ? $arg == 0 {
        0 -> *$cw
        return
    }
    ram imut $loc: u16 = @fs_resolve($arg, @_cwd())
    ? $loc == 0xFFFF { @eperr() return }
    ? @fs_type(@loc_dev($loc), @loc_node($loc)) != FS_DIR { @eperr() return }
    $loc -> *$cw
}

@_resolve_parent($path: u16, $parent_loc_out: ptr ram u16) -> u16 {
    ram ptr u8 $p = $path
    ram mut $last_slash: u16 = 0xFFFF
    ram mut $i: u16 = 0
    loop 0..64 -> $j {
        ram imut $c: u8 = *($p + $i)
        ? $c == 0 { 64 -> $j } : {
            ? $c == 47 { $i -> $last_slash }
            $i + 1 -> $i
        }
    }
    ram imut $cwd_loc: u16 = @_cwd()
    ram mut $parent_loc: u16 = $cwd_loc
    ram mut $fn_offset: u16 = 0
    ? $last_slash != 0xFFFF {
        ram ptr u8 $slash_ptr = $p + $last_slash
        0 -> *$slash_ptr
        ? $last_slash == 0 {
            0 -> $parent_loc
        } : {
            @fs_resolve($path, $cwd_loc) -> $parent_loc
        }
        47 -> *$slash_ptr
        $last_slash + 1 -> $fn_offset
    }
    $parent_loc -> *$parent_loc_out
    return $path + $fn_offset
}

# Resolve $path to a file, creating it in its parent directory if it does not
# exist. Returns the packed location, or 0xFFFF if the parent is missing, the
# volume is full, or $path names a directory.
@_open_file($path: u16) -> u16 {
    ram mut $parent_loc: u16 = 0
    ram imut $fn_ptr: u16 = @_resolve_parent($path, &$parent_loc)
    ? $parent_loc == 0xFFFF { return 0xFFFF }
    ram mut $loc: u16 = @fs_resolve($path, @_cwd())
    ? $loc == 0xFFFF {
        # fs_mknode returns a bare node index; pack it with the parent's
        # device so a file on a mounted volume lives on that device.
        ram imut $nn: u16 = @fs_mknode(@loc_dev($parent_loc), @loc_node($parent_loc), $fn_ptr, FS_FILE)
        ? $nn == 0xFFFF { return 0xFFFF }
        return @loc(@loc_dev($parent_loc), $nn)
    }
    ? @fs_type(@loc_dev($loc), @loc_node($loc)) != FS_FILE { return 0xFFFF }
    return $loc
}

@_mkdir_new($arg: u16, $type: u8) {
    ? $arg == 0 { @eperr() return }
    ram mut $parent_loc: u16 = 0
    ram imut $fn: u16 = @_resolve_parent($arg, &$parent_loc)
    ? $parent_loc == 0xFFFF { @eperr() return }
    ? @fs_mknode(@loc_dev($parent_loc), @loc_node($parent_loc), $fn, $type) == 0xFFFF { @eperr() }
}
@cmd_mkdir($arg: u16) { @_mkdir_new($arg, FS_DIR) }
@cmd_new($arg: u16) { @_mkdir_new($arg, FS_FILE) }

@cmd_cat($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $loc: u16 = @fs_resolve($arg, @_cwd())
    ? $loc == 0xFFFF { @eperr() return }
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $n: u16 = @loc_node($loc)
    ? @fs_type($dev, $n) != FS_FILE { @eperr() return }
    ram imut $len: u16 = @fs_len($dev, $n)
    loop 0..$len -> $k { @putc(@fs_data_byte($dev, $n, $k)) }
    @nl()
}

# Delete $node and its whole subtree (depth-first): children first, so each dir
# is empty by the time @fs_delete reaches it. fs_delete only marks nodes FS_FREE
# (no index shifting), so the scan stays valid while we recurse.
# First child of ($dev, $dir) by node index, or 0xFFFF. Does not cross mounts.
@_first_child($dev: u8, $dir: u16) -> u16 {
    loop 0..@fs_nnodes($dev) -> $i {
        ? @fs_is_child($dev, $i, $dir) == 1 { return $i }
    }
    return 0xFFFF
}

# Delete $node and its whole subtree, iteratively: each pass walks down to a
# node without children and deletes it, so a directory is always empty by the
# time it is deleted. Runs in constant stack regardless of depth.
@_rm_tree($dev: u8, $node: u16) {
    loop 0..(@fs_nnodes($dev) + 1) -> $pass {
        ram mut $x: u16 = $node
        loop 0..64 -> $d {
            ram imut $c: u16 = @_first_child($dev, $x)
            ? $c == 0xFFFF { 64 -> $d } : { $c -> $x }
        }
        @fs_delete($dev, $x)
        ? $x == $node { return }
    }
}

@cmd_rm($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram ptr u8 $a = $arg
    ram mut $len: u16 = 0
    loop 0..64 -> $k {
        ? *($a + $k) == 0 { 64 -> $k } : { $k + 1 -> $len }
    }
    # "dir/*", "/*" or "*": drop the trailing '*' and wipe the directory's
    # whole contents recursively, leaving the directory itself in place.
    ? $len > 0 {
        ? *($a + ($len - 1)) == 42 {
            0 -> *($a + ($len - 1))
            ram imut $d: u16 = @fs_resolve($arg, @_cwd())
            ? $d == 0xFFFF { @eperr() return }
            ram imut $dv: u8 = @loc_dev($d)
            ram imut $dn: u16 = @loc_node($d)
            loop 0..@fs_nnodes($dv) -> $i {
                ? @fs_is_child($dv, $i, $dn) == 1 { @_rm_tree($dv, $i) }
            }
            return
        }
    }
    ram imut $loc: u16 = @fs_resolve($arg, @_cwd())
    ? $loc == 0xFFFF { @eperr() return }
    ? @loc_node($loc) == 0 { @eperr() return }
    @_rm_tree(@loc_dev($loc), @loc_node($loc))
}

# Copy file ($sd:$sn) into directory ($dd:$dn), keeping its name. Crosses devices
# (so it works between the internal EEPROM and a mounted external volume). Returns
# the new node, or 0xFFFF on failure.
@_fs_copy($sd: u8, $sn: u16, $dd: u8, $dn: u16) -> u16 {
    ram ptr u8 $nm = NAME_BUF
    loop 0..FS_NAMELEN -> $j {
        ram imut $c: u8 = @fs_name_byte($sd, $sn, $j)
        $c -> *($nm + $j)
    }
    0 -> *($nm + FS_NAMELEN)
    ram imut $new: u16 = @fs_mknode($dd, $dn, $nm, FS_FILE)
    ? $new == 0xFFFF { return 0xFFFF }
    ram imut $len: u16 = @fs_len($sd, $sn)
    loop 0..$len -> $k {
        ram imut $b: u8 = @fs_data_byte($sd, $sn, $k)
        @fs_append_byte($dd, $new, $b)
    }
    return $new
}

# cp <file> <dir>   copy a file into a directory (same or another device).
@cmd_cp($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $dst: u16 = @_split($arg)
    ? $dst == 0 { @eperr() return }
    ram imut $sloc: u16 = @fs_resolve($arg, @_cwd())
    ? $sloc == 0xFFFF { @eperr() return }
    ram imut $dloc: u16 = @fs_resolve($dst, @_cwd())
    ? $dloc == 0xFFFF { @eperr() return }
    ram imut $sd: u8  = @loc_dev($sloc)
    ram imut $sn: u16 = @loc_node($sloc)
    ram imut $dd: u8  = @loc_dev($dloc)
    ram imut $dn: u16 = @loc_node($dloc)
    ? @fs_type($sd, $sn) != FS_FILE { @eperr() return }
    ? @fs_type($dd, $dn) != FS_DIR { @eperr() return }
    ? @_fs_copy($sd, $sn, $dd, $dn) == 0xFFFF { @eperr() }
}

# mv <node> <dir>   move into a directory. Same device = re-parent (no copy);
# across devices a file is copied then the source removed.
@cmd_mv($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $dst: u16 = @_split($arg)
    ? $dst == 0 { @eperr() return }
    ram imut $sloc: u16 = @fs_resolve($arg, @_cwd())
    ? $sloc == 0xFFFF { @eperr() return }
    ? @loc_node($sloc) == 0 { @eperr() return }
    ram imut $dloc: u16 = @fs_resolve($dst, @_cwd())
    ? $dloc == 0xFFFF { @eperr() return }
    ? $dloc == $sloc { @eperr() return }
    ram imut $sd: u8  = @loc_dev($sloc)
    ram imut $sn: u16 = @loc_node($sloc)
    ram imut $dd: u8  = @loc_dev($dloc)
    ram imut $dn: u16 = @loc_node($dloc)
    ? @fs_type($dd, $dn) != FS_DIR { @eperr() return }
    ? $sd == $dd {
        ram mut $temp: u16 = $dn
        loop 0..8 -> $step {
            ? $temp == $sn { @eperr() return }
            @fs_parent($sd, $temp) -> $temp
        }
        @blk_write($sd, @_nbase($sn) + 1, $dn)
    } : {
        ? @fs_type($sd, $sn) != FS_FILE { @eperr() return }
        ? @_fs_copy($sd, $sn, $dd, $dn) == 0xFFFF { @eperr() return }
        @fs_delete($sd, $sn)
    }
}

# `ls` tree walk, iterative (constant stack). Locations are packed
# (device, node). A mountpoint is listed with the children of the mounted
# volume's root. Siblings are visited in node-index order; per-depth
# "last child" flags in TREE_LAST pick the connector columns.

# The location whose children are listed under $loc: the mounted root for a
# mountpoint, else $loc itself.
@_tw_cont($loc: u16) -> u16 {
    ram imut $m: u8 = @mount_at($loc)
    ? $m != 0xFF { return @loc($m, 0) }
    return $loc
}
# First listed child of $loc, or 0xFFFF.
@_tw_first($loc: u16) -> u16 {
    ram imut $c: u16 = @_tw_cont($loc)
    ram imut $dev: u8 = @loc_dev($c)
    ram imut $k: u16 = @_first_child($dev, @loc_node($c))
    ? $k == 0xFFFF { return 0xFFFF }
    return @loc($dev, $k)
}
# Next sibling of $loc (same device, same parent, higher index), or 0xFFFF.
@_tw_next($loc: u16) -> u16 {
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $node: u16 = @loc_node($loc)
    ram imut $par: u16 = @fs_parent($dev, $node)
    loop ($node + 1)..@fs_nnodes($dev) -> $i {
        ? @fs_is_child($dev, $i, $par) == 1 { return @loc($dev, $i) }
    }
    return 0xFFFF
}

@_tw_line($loc: u16, $depth: u16, $last: u8, $more: u8) {
    ram ptr u8 $tl = TREE_LAST
    ? $depth > 0 {
        loop 1..$depth -> $a {
            ? *($tl + $a) == 1 { @putm(MSG_SP4) } : { @putm(MSG_BAR) }
        }
        ? $last == 1 { @putm(MSG_LAST) } : { @putm(MSG_MID) }
        $last -> *($tl + $depth)
    }
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $node: u16 = @loc_node($loc)
    @_pname($dev, $node)
    ? @fs_type($dev, $node) == FS_DIR { @putc(47) }
    ? $more == 1 { @putm(MSG_MORE) }
    @nl()
}

@_tree($root: u16) {
    ram imut $rc: u16 = @_tw_cont($root)
    ram mut $x: u16 = @_tw_first($root)
    ram mut $more: u8 = 0
    ? $x != 0xFFFF { 1 -> $more }
    @_tw_line($root, 0, 1, 0)
    ram mut $depth: u16 = 1
    loop 0..300 -> $guard {
        ? $x == 0xFFFF { 300 -> $guard } : {
            ram mut $last: u8 = 0
            ? @_tw_next($x) == 0xFFFF { 1 -> $last }
            ram imut $child: u16 = @_tw_first($x)
            ram mut $deeper: u8 = 0
            ? $child != 0xFFFF { 1 -> $deeper }
            ram mut $elide: u8 = 0
            ? $depth >= 13 { $deeper -> $elide  0 -> $deeper }
            @_tw_line($x, $depth, $last, $elide)
            ? $deeper == 1 {
                $child -> $x
                $depth + 1 -> $depth
            } : {
                # Advance to the next sibling, climbing while there is none.
                loop 0..64 -> $up {
                    ram imut $s: u16 = @_tw_next($x)
                    ? $s != 0xFFFF {
                        $s -> $x
                        64 -> $up
                    } : {
                        ram imut $dev: u8 = @loc_dev($x)
                        ram imut $p: u16 = @loc($dev, @fs_parent($dev, @loc_node($x)))
                        ? $p == $rc {
                            0xFFFF -> $x
                            64 -> $up
                        } : {
                            # A mounted volume's root is shown as its mountpoint.
                            ? @loc_node($p) == 0 { @mount_mp_of($dev) -> $x } : { $p -> $x }
                            $depth - 1 -> $depth
                        }
                    }
                }
            }
        }
    }
}

# ls [path]   list a directory and everything under it.
@cmd_ls($arg: u16) {
    ram mut $loc: u16 = @_cwd()
    ? $arg != 0 {
        @fs_resolve($arg, @_cwd()) -> $loc
        ? $loc == 0xFFFF { @eperr() return }
    }
    @_tree($loc)
}

# fmt [dev]   wipe a filesystem and re-create an empty root. No argument formats
# the internal EEPROM (DEV_ROOT); `fmt 1`/`fmt 2` format another on-chip or the
# external I2C volume. Use it to clear stale data from the (non-volatile) storage.
@cmd_fmt($arg: u16) {
    ram mut $dev: u8 = DEV_ROOT
    ? $arg != 0 { @atoi($arg) & 0xFF -> $dev }
    ? @blk_present($dev) == 0 { @eperr() return }
    @fs_format($dev)
    ? $dev == DEV_ROOT {
        ram ptr u16 $cw = CWD_LOC
        0 -> *$cw
        @_seed_init()
    }
}

# mnt <dev> <path>   redirect directory <path> to device <dev> (formats if blank)
@cmd_mount($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $pa: u16 = @_split($arg)
    ? $pa == 0 { @eperr() return }
    ram ptr u8 $dp = $arg
    ram imut $dev: u8 = @atoi($dp) & 0xFF
    ram imut $loc: u16 = @fs_resolve($pa, @_cwd())
    ? $loc == 0xFFFF { @eperr() return }
    ? @fs_type(@loc_dev($loc), @loc_node($loc)) != FS_DIR { @eperr() return }
    ? @blk_present($dev) == 0 { @eperr() return }
    ? @fs_blank($dev) == 1 { @fs_format($dev) }
    ? @blk_error() != 0 { return }
    ? @mount_add($loc, $dev) == 0 { @eperr() }
}
@cmd_umount($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $loc: u16 = @fs_resolve($arg, @_cwd())
    ? $loc == 0xFFFF { @eperr() return }
    ? @mount_remove_dev(@loc_dev($loc)) == 0 { @eperr() }
}

# Run a file as a script: one command per line.
@cmd_run($arg: u16) {
    ? $arg == 0 { @eperr() return }
    # Scripts may run scripts; each level costs stack. Refuse a level the
    # calling process has no room for.
    ? @stk_deep() == 1 { @eperr() return }
    # a trailing " &" runs the script as a background process
    ram imut $rest: u16 = @_split($arg)
    ram mut $bg: u8 = 0
    ? $rest != 0 {
        ram ptr u8 $r = $rest
        ? *$r == 38 { 1 -> $bg }
    }
    ram imut $loc: u16 = @fs_resolve($arg, @_cwd())
    ? $loc == 0xFFFF { @eperr() return }
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $node: u16 = @loc_node($loc)
    ? @fs_type($dev, $node) != FS_FILE { @eperr() return }
    ? $bg == 1 {
        ram imut $pid: u8 = @proc_alloc()
        ? $pid == 0xFF { @eperr() return }
        ram imut $ba: u16 = BG_FILE + ($pid * 2)
        ram ptr u16 $bf = $ba
        $loc -> *$bf
        @proc_start($pid, &@bg_run)
        return
    }
    ram imut $len: u16 = @fs_len($dev, $node)
    ram ptr u8 $sb = SCRATCH
    ram mut $j: u16 = 0
    loop 0..$len -> $k {
        ram imut $c: u8 = @fs_data_byte($dev, $node, $k)
        ? $c == 10 {
            0 -> *($sb + $j)
            @cmd_exec(SCRATCH)
            0 -> $j
        } : {
            ? $j < 78 {
                $c -> *($sb + $j)
                $j + 1 -> $j
            }
        }
    }
    ? $j > 0 {
        0 -> *($sb + $j)
        @cmd_exec(SCRATCH)
    }
}

# --- memory / IO ---
@cmd_peek($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $addr: u16 = @_hex16($arg)
    ram ptr u8 $m = $addr
    @put_hex(*$m)
    @nl()
}
@cmd_poke($arg: u16) {
    ram imut $varg: u16 = @_split($arg)
    ? $varg == 0 { @eperr() return }
    ram imut $addr: u16 = @_hex16($arg)
    ram imut $val: u16 = @_hex16($varg)
    ram ptr u8 $m = $addr
    ($val & 0xFF) -> *$m
}

# sbi/cbi <addr> <bit>   set or clear a single bit of the byte at <addr> via
# read-modify-write, so the other 7 bits are preserved (e.g. drive one GPIO pin
# without disturbing the rest of the port). <addr> is hex, <bit> is 0..7.
@_setclr($arg: u16, $set: u8) {
    ram imut $barg: u16 = @_split($arg)
    ? $barg == 0 { @eperr() return }
    ram imut $addr: u16 = @_hex16($arg)
    ram imut $bit: u16 = @_hex16($barg)
    ram mut $mask: u8 = 1
    loop 0..$bit -> $i { $mask * 2 -> $mask }
    ram ptr u8 $m = $addr
    ? $set == 1 { *$m | $mask -> *$m } : { *$m & ~$mask -> *$m }
}
@cmd_sbi($arg: u16) { @_setclr($arg, 1) }
@cmd_cbi($arg: u16) { @_setclr($arg, 0) }

# slp <ticks>   sleep this (shell) process for <ticks> timer ticks, yielding the
# CPU to other processes meanwhile.
@cmd_slp($arg: u16) {
    ? $arg == 0 { @eperr() return }
    @sys_sleep(@atoi($arg))
}
@cmd_kill($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $pid: u16 = @atoi($arg)
    ? ($pid - 1) >= 2 { @eperr() return }
    @proc_kill($pid & 0xFF)
}

# Background job: run the script at BG_FILE + pid*2 line by line, yielding between
# commands so the shell stays responsive.
# hex <file> <hh hh ...>   append bytes given as hex pairs to <file> (created if
# missing). Spaces between pairs are optional. Used to install binary files
# such as driver images over the serial console.
@cmd_hex($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $data: u16 = @_split($arg)
    ? $data == 0 { @eperr() return }
    # Validate the whole payload before creating or touching the file.
    ram ptr u8 $d = $data
    ram mut $n: u16 = 0
    ram mut $i: u16 = 0
    loop 0..64 -> $k {
        ram imut $c: u8 = *($d + $i)
        ? $c == 0 { 64 -> $k } : {
            ? $c == 32 { $i + 1 -> $i } : {
                ? @_hexdig($c) == 16 { @eperr() return }
                ? @_hexdig(*($d + $i + 1)) == 16 { @eperr() return }
                $i + 2 -> $i
                $n + 1 -> $n
            }
        }
    }
    ? $n == 0 { @eperr() return }
    ram imut $loc: u16 = @_open_file($arg)
    ? $loc == 0xFFFF { @eperr() return }
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $node: u16 = @loc_node($loc)
    0 -> $i
    loop 0..$n -> $k {
        loop 0..64 -> $q {
            ? *($d + $i) == 32 { $i + 1 -> $i } : { 64 -> $q }
        }
        ram imut $hi: u8 = @_hexdig(*($d + $i))
        ram imut $lo: u8 = @_hexdig(*($d + $i + 1))
        @fs_append_byte($dev, $node, ($hi * 16) + $lo)
        $i + 2 -> $i
    }
}

# Number argument: "0x.." hex, otherwise decimal arithmetic as in `set`.
@_num($p: u16) -> u16 {
    ? $p == 0 { return 0 }
    ram ptr u8 $c = $p
    ? *$c == 48 { ? *($c + 1) == 120 { return @_hex16($c) } }
    return @_eval($p)
}

@_drv_fault($rc: u8) {
    @putc(33)
    @put_u16($rc)
    @nl()
}

# drv            list resident drivers (slot, name, code bytes)
# drv ls         list installed drivers (device, name, image bytes)
# drv ld <name>  load drv/<name> and run its init op
# drv ul <name>  unload a resident driver
@cmd_drv($arg: u16) {
    ? $arg == 0 {
        @drv_list()
        return
    }
    ram imut $name: u16 = @_split($arg)
    ram ptr u8 $op = $arg
    ? $name == 0 {
        # drv ls: the driver index (installed images)
        ? *$op == 108 { ? *($op + 1) == 115 { ? *($op + 2) == 0 {
            @drv_index()
            return
        } } }
        @eperr()
        return
    }
    ? @_streq($op, "ld") == 1 {
        ? @drv_load($name) == 0xFF {
            ? @drv_last_fault() != 0 { @_drv_fault(@drv_last_fault()) } : { @eperr() }
        }
        return
    }
    ? @_streq($op, "ul") == 1 {
        ram imut $s: u8 = @drv_slot($name)
        ? $s == 0xFF { @eperr() return }
        ? @drv_unload($s) == 0 { @eperr() }
        return
    }
    @eperr()
}

# io <name> <op> [a] [b]   run op i(nit), r(ead), w(rite) or c(trl) of driver
# <name>, loading it on first use. A result left by the op is printed
# (signed if the image is flagged so).
@cmd_io($arg: u16) {
    ? @_io_run($arg) == 0 { return }
    ? @vm_has_result() == 1 {
        ram imut $v: u16 = @vm_result()
        ? @drv_signed($io_slot) == 1 {
            ? $v >= 0x8000 {
                @putc(45)
                @put_u16(0 - $v)
                @nl()
                return
            }
        }
        @put_u16($v)
        @nl()
    }
}

# Parse and run an `io` argument line. Returns 1 on success (result, if any,
# in @vm_result), 0 after printing the error.
ram mut $io_slot: u8 = 0
@_io_run($arg: u16) -> u8 {
    ? $arg == 0 { @eperr() return 0 }
    ram imut $opp: u16 = @_split($arg)
    ? $opp == 0 { @eperr() return 0 }
    ram imut $ap: u16 = @_split($opp)
    ram mut $bp: u16 = 0
    ? $ap != 0 { @_split($ap) -> $bp }
    ram ptr u8 $o = $opp
    ram mut $op: u8 = 0xFF
    switch *$o {
        105 -> { 0 -> $op }     # i
        114 -> { 1 -> $op }     # r
        119 -> { 2 -> $op }     # w
        99  -> { 3 -> $op }     # c
    }
    ? $op == 0xFF { @eperr() return 0 }
    ram imut $a: u16 = @_num($ap)
    ram imut $b: u16 = @_num($bp)
    ram imut $s: u8 = @drv_load($arg)
    ? $s == 0xFF {
        ? @drv_last_fault() != 0 { @_drv_fault(@drv_last_fault()) } : { @eperr() }
        return 0
    }
    $s -> $io_slot
    ram imut $rc: u8 = @vm_call($s, $op, $a, $b)
    ? $rc == VM_NOOP { @eperr() return 0 }
    ? $rc != 0 { @_drv_fault($rc) return 0 }
    return 1
}

# Run one top-level command line, then report a storage failure it caused as
# "!io <dev>" (see fs/block.ik).
@cmd_line($line: u16) {
    @blk_clear()
    @cmd_exec($line)
    ram imut $e: u8 = @blk_error()
    ? $e != 0 {
        @putm(MSG_IO)
        @put_u16($e - 1)
        @nl()
        @blk_clear()
    }
}

@bg_run() {
    @sei()
    ram imut $pid: u8 = @getpid()
    ram ptr u16 $bf = BG_FILE + ($pid * 2)
    ram imut $loc: u16 = *$bf
    ram imut $dev: u8 = @loc_dev($loc)
    ram imut $node: u16 = @loc_node($loc)
    ram imut $len: u16 = @fs_len($dev, $node)
    ram imut $sba: u16 = BG_SCRATCH + (($pid - 1) * 64)
    ram ptr u8 $sb = $sba
    ram mut $k: u16 = 0
    ram mut $j: u16 = 0
    loop * {
        ? $k >= $len {
            ? $j > 0 {
                0 -> *($sb + $j)
                @cmd_line($sb)
            }
            @sys_exit()
        }
        ram imut $pid2: u8 = @getpid()
        ram ptr u16 $bf2 = BG_FILE + ($pid2 * 2)
        ram imut $loc2: u16 = *$bf2
        ram imut $c: u8 = @fs_data_byte(@loc_dev($loc2), @loc_node($loc2), $k)
        ? $c == 10 {
            0 -> *($sb + $j)
            @cmd_line($sb)
            0 -> $j
            @sys_yield()
        } : {
            ? $j < 62 {
                $c -> *($sb + $j)
                $j + 1 -> $j
            }
        }
        $k + 1 -> $k
    }
}

# Parse and dispatch one command.
# Index of the shell command named $cmd, or 0xFF. The names live in flash,
# NUL separated and terminated by an empty name; a name's position is its case
# number in the dispatch in @cmd_exec.
@_cmd_index($cmd: ptr ram u8) -> u8 {
    flash str $CMD_NAMES = "set\x00if\x00rep\x00ps\x00up\x00cls\x00say\x00pwd\x00cd\x00ls\x00mkd\x00new\x00cat\x00rm\x00cp\x00mv\x00fmt\x00mnt\x00umnt\x00run\x00peek\x00poke\x00sbi\x00cbi\x00slp\x00spi\x00i2c\x00adc\x00kill\x00hex\x00drv\x00io\x00\x00"
    ram mut $pos: u16 = 0
    loop 0..64 -> $idx {
        ? $CMD_NAMES[$pos] == 0 { return 0xFF }
        ram mut $eq: u8 = 1
        ram mut $i: u16 = 0
        loop 0..16 -> $k {
            ram imut $t: u8 = $CMD_NAMES[$pos + $i]
            ? $t != *($cmd + $i) { 0 -> $eq }
            $i + 1 -> $i
            ? $t == 0 { 16 -> $k }
        }
        ? $eq == 1 { return $idx & 0xFF }
        $pos + $i -> $pos
    }
    return 0xFF
}

@cmd_exec($line: u16) {
    ram ptr u8 $p = $line
    ram mut $redir_idx: u16 = 0xFFFF
    ram mut $redir_mode: u8 = 0
    loop 0..64 -> $i {
        ram imut $c: u8 = *($p + $i)
        ? $c == 62 { # '>'
            ? $redir_mode == 0 {
                ram imut $next: u8 = *($p + $i + 1)
                ? $next == 62 { 2 -> $redir_mode } : { 1 -> $redir_mode }
                $i -> $redir_idx
                64 -> $i
            }
        }
        ? $c == 0 { 64 -> $i }
    }

    ? $redir_mode > 0 {
        ram mut $fn: u16 = $redir_idx + 1
        ? $redir_mode == 2 { $fn + 1 -> $fn }
        # Skip leading spaces of filename
        loop 0..64 -> $j {
            ram imut $fc: u8 = *($p + $fn)
            ? $fc != 32 { 64 -> $j } : { $fn + 1 -> $fn }
        }
        # Terminate filename at first trailing space or NUL
        ram mut $fe: u16 = $fn
        loop 0..64 -> $j {
            ram imut $fc: u8 = *($p + $fe)
            ? $fc == 0 { 64 -> $j }
            ? $fc == 32 {
                0 -> *($p + $fe)
                64 -> $j
            }
            $fe + 1 -> $fe
        }
        # Truncate command part before redirection (and trailing spaces)
        0 -> *($p + $redir_idx)
        loop 0..64 -> $j {
            ? $redir_idx == 0 { 64 -> $j } : {
                $redir_idx - 1 -> $redir_idx
                ? *($p + $redir_idx) == 32 {
                    0 -> *($p + $redir_idx)
                } : {
                    64 -> $j
                }
            }
        }

        # Resolve or create the file
        ram imut $loc: u16 = @_open_file($p + $fn)
        ? $loc == 0xFFFF { @eperr() return }

        # For '>' overwrite redirection, truncate file to 0 length
        ? $redir_mode == 1 {
            @fs_truncate(@loc_dev($loc), @loc_node($loc))
        }

        # Set redirection globals
        ram ptr u8 $rm = REDIRECT_MODE
        ram ptr u8 $rd = REDIRECT_DEV
        ram ptr u16 $rn = REDIRECT_NODE
        $redir_mode -> *$rm
        @loc_dev($loc) -> *$rd
        @loc_node($loc) -> *$rn

        # Run command with output redirected
        @_cmd_dispatch($line)

        # Reset redirection mode
        0 -> *$rm
        return
    }

    @_cmd_dispatch($line)
}

# Run one command (redirection already applied). Kept out of @cmd_exec so a
# redirected command does not stack a second copy of @cmd_exec's frame.
@_cmd_dispatch($line: u16) {
    ram ptr u8 $cmd = $line
    ? *$cmd == 0 { return }
    ram imut $raw: u16 = @_split($line)
    ram imut $ci: u8 = @_cmd_index($cmd)
    ? $ci == 0xFF { @eperr() return }
    # Commands are called through a function pointer, so each keeps its own
    # stack frame instead of being merged into this one.
    ram mut $f: fn(u16) = &@cmd_set
    ram mut $arg: u16 = $raw
    # set / if / rep evaluate their own arguments (and may defer `$var`
    # expansion to each run of a loop body), so they get the raw text.
    ? $ci >= 3 {
        0 -> $arg
        ? $raw != 0 {
            @_expand($raw, EXPAND)
            EXPAND -> $arg
        }
    }
    switch $ci {
        1 -> { &@cmd_if -> $f }
        2 -> { &@cmd_repeat -> $f }
        3 -> { &@cmd_ps -> $f }
        4 -> { &@cmd_uptime -> $f }
        5 -> { &@cmd_clear -> $f }
        6 -> { &@cmd_say -> $f }
        7 -> { &@cmd_pwd -> $f }
        8 -> { &@cmd_cd -> $f }
        9 -> { &@cmd_ls -> $f }
        10 -> { &@cmd_mkdir -> $f }
        11 -> { &@cmd_new -> $f }
        12 -> { &@cmd_cat -> $f }
        13 -> { &@cmd_rm -> $f }
        14 -> { &@cmd_cp -> $f }
        15 -> { &@cmd_mv -> $f }
        16 -> { &@cmd_fmt -> $f }
        17 -> { &@cmd_mount -> $f }
        18 -> { &@cmd_umount -> $f }
        19 -> { &@cmd_run -> $f }
        20 -> { &@cmd_peek -> $f }
        21 -> { &@cmd_poke -> $f }
        22 -> { &@cmd_sbi -> $f }
        23 -> { &@cmd_cbi -> $f }
        24 -> { &@cmd_slp -> $f }
        25 -> { &@cmd_spi -> $f }
        26 -> { &@cmd_i2c -> $f }
        27 -> { &@cmd_adc -> $f }
        28 -> { &@cmd_kill -> $f }
        29 -> { &@cmd_hex -> $f }
        30 -> { &@cmd_drv -> $f }
        31 -> { &@cmd_io -> $f }
    }
    @$f($arg)
}
