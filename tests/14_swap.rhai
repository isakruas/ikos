// ikOS boot disk swap.
//
// The kernel carries no extension driver: images come from /drv on the boot
// disk, so one kernel build serves any disk. Disk A (tests/disks/swap_a.txt)
// declares the LM75 only; disk B (swap_b.txt, another volume id) declares the
// LM75 and a PCF8574 and stores the images in another order.
//
// Hot swap: a device declared against disk A reports E_LOAD (17) once disk B
// is in place, even if B holds a valid image at the same location; declaring
// it again finds the image on B. Cold swap: a reset boots B's configuration.

fn cmd(line) {
    uart_clear();
    uart_send(line);
    uart_byte(13);
    step_until_uart("$ ", 80000000);
    uart_text()
}

fn body_of(raw) {
    let lines = raw.split("\n");
    let n = lines.len();
    if n <= 2 { return ""; }
    let out = "";
    for i in 1..(n - 1) {
        if i > 1 { out += "\n"; }
        out += lines[i];
    }
    out
}

fn out_is(name, raw, s) {
    let b = body_of(raw);
    if b != s { log(name + ": got `" + b + "`, want `" + s + "`"); }
    check(name, b == s);
}

fn chips() {
    load_device("lm75");
    load_device("pcf8574");
}

build("boot.ik");
load_device("tests/devices/disk_swap_a.rhai");
chips();
check("boots from disk A", step_until_uart("$ ", 120000000));
out_is("the sensor reads", cmd("io temp rd"), "250");
check("disk A declares no expander", !body_of(cmd("dev")).contains("pcf8574"));
check("disk A carries no expander image", !body_of(cmd("drv")).contains("pcf8574"));

// ===== hot swap ============================================================
unload_devices();
load_device("tests/devices/disk_swap_b.rhai");
chips();
out_is("a device declared against disk A no longer loads", cmd("io temp rd"), "!17");
check("drv lists disk B's images", body_of(cmd("drv")).contains("pcf8574 95"));
out_is("drop the device", cmd("dev rm temp"), "");
out_is("declare it against disk B", cmd("dev add temp lm75 i2c0 48"), "");
out_is("the sensor reads from disk B's image", cmd("io temp rd"), "250");

// ===== cold swap ===========================================================
reset();
check("the same kernel boots disk B", step_until_uart("$ ", 120000000));
check("disk B's expander is declared", body_of(cmd("dev")).contains("out pcf8574 out i2c0 20"));
out_is("the expander answers", cmd("io out wr 0x0F"), "");
out_is("and reads back", cmd("io out rd"), "15");
out_is("the sensor reads", cmd("io temp rd"), "250");

// ===== back to disk A =======================================================
unload_devices();
load_device("tests/devices/disk_swap_a.rhai");
chips();
reset();
check("disk A boots again", step_until_uart("$ ", 120000000));
check("without the expander", !body_of(cmd("dev")).contains("pcf8574"));
out_is("the sensor reads", cmd("io temp rd"), "250");
