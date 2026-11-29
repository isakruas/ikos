// ikOS extension drivers.
//
// The boot disk (tests/disks/ext.txt) carries the LM75 and PCF8574 images and
// three test images; /etc/boot declares `temp` (lm75 at 0x48) and `out`
// (pcf8574 at 0x20). Covers loading at boot, the uniform io interface, script
// automation, the two-slot LRU cache, installing an image at run time, image
// validation, cache invalidation and every class of interpreter fault.
//
// The install lines between the ikdasm markers are generated from
// drivers/ikd/*.s by `tools/ikdasm.py --sync`; do not edit them by hand.

build("boot.ik");
load_device("tests/devices/disk_ext.rhai");
load_device("lm75");            // temperature sensor at 0x48, reads 25.0 C
load_device("pcf8574");         // 8-bit I/O expander at 0x20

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
fn has(name, raw, s)     { check(name, body_of(raw).contains(s)); }
fn no_err(name, raw)     { check(name, !body_of(raw).contains("?") && !body_of(raw).contains("!")); }
fn install(lines) {
    let ok = true;
    for l in lines { if body_of(cmd(l)) != "" { ok = false; } }
    ok
}

// ikdasm:begin drivers/ikd/lm75.sh
let LM75 = [
    "hex drv/lm75 494B44016144000726FF0051010023343001000100233401",
    "hex drv/lm75 00235501012334300330043001010719091E010118160105",
    "hex drv/lm75 1200010023340101235503235530010030000701081B0901",
    "hex drv/lm75 101B16215D073011010212103002090128120118101B215D",
    "hex drv/lm75 24300201281B215D243001300F",
];
// ikdasm:end

check("kernel reaches the shell prompt", step_until_uart("$ ", 120000000));

// ===== devices and the driver index ========================================
let devs = cmd("dev");
has("temp is an lm75 on i2c0 at 0x48", devs, "temp lm75 val i2c0 48");
has("out is a pcf8574 on i2c0 at 0x20", devs, "out pcf8574 out i2c0 20");
let drv = body_of(cmd("drv"));
check("built-ins are listed", drv.contains("uart -") && drv.contains("at24 -"));
check("images are listed with their size", drv.contains("lm75 109") && drv.contains("pcf8574 95"));
check("both images are resident after boot", drv.contains("lm75 109 *") && drv.contains("pcf8574 95 *"));
check("test images are installed, not resident", drv.contains("spin ") && !drv.contains("spin 14 *"));

// ===== uniform io ==========================================================
out_is("temperature in tenths of a degree", cmd("io temp rd"), "250");
out_is("pcf8574 init released the port", cmd("io out rd"), "255");
no_err("write the port", cmd("io out wr 0x5A"));
out_is("the expander holds 0x5A", cmd("io out rd"), "90");
no_err("clear pin 1", cmd("io out ctl 1 0"));
out_is("only pin 1 changed", cmd("io out rd"), "88");
no_err("set pin 0", cmd("io out ctl 0 1"));
out_is("pin 0 is high", cmd("io out rd"), "89");
out_is("lm75 has no ctl", cmd("io temp ctl 0"), "!14");

// ===== automation: read the sensor, drive the expander =====================
no_err("result into a variable", cmd("set t io temp rd"));
out_is("the variable holds it", cmd("say $t"), "250");
no_err("write a script", cmd("say set t io temp rd > hot"));
// "if $t gt 200 io out ctl 7 0\n", written with hex so `$t` is not expanded now
no_err("append the rule", cmd("hex hot 6966202474206774203230302069"));
no_err("append the rule (rest)", cmd("hex hot 6F206F75742063746C203720300A"));
no_err("release every pin", cmd("io out wr 0xFF"));
no_err("run the script", cmd("run hot"));
out_is("25.0 C > 20.0 C cleared pin 7", cmd("io out rd"), "127");

// ===== LRU cache: a third image evicts the oldest ==========================
no_err("declare a device served by the nap image", cmd("dev add n nap"));
no_err("nap sleeps and returns", cmd("io n rd"));
let d2 = body_of(cmd("drv"));
check("nap is resident now", d2.contains("nap 17 *"));
check("only two images are resident", d2.split("*").len() == 3);
out_is("lm75 is read again from the disk", cmd("io temp rd"), "250");

// ===== faults are contained ================================================
no_err("spin device", cmd("dev add s spin"));
out_is("an endless loop runs out of budget", cmd("io s rd"), "!5");
no_err("sp device", cmd("dev add p sp"));
out_is("stack underflow", cmd("io p rd"), "!2");
out_is("driving a pin the uart holds", cmd("io p wr"), "!6");
out_is("an op the image lacks", cmd("io p ctl"), "!14");
out_is("the sensor still works", cmd("io temp rd"), "250");
check("every fault left the shell usable", body_of(cmd("say ok")) == "ok");

// ===== declaring devices at run time =======================================
no_err("drop the fault devices", cmd("dev rm s"));
no_err("and the other", cmd("dev rm p"));
out_is("an unknown driver", cmd("dev add x nothere"), "E4");
out_is("address already taken on the bus", cmd("dev add t2 lm75 i2c0 48"), "E5");
out_is("a chip that is not there fails init (NACK)", cmd("dev add t3 lm75 i2c0 49"), "E6 11");
out_is("the failed device was not kept", cmd("io t3 rd"), "?");
out_is("a name in use", cmd("dev add temp lm75 i2c0 4A"), "E3");
no_err("fill the table", cmd("dev add z8 nap"));
no_err("fill the last slot", cmd("dev add z9 nap"));
out_is("the table holds 8 devices", cmd("dev add za nap"), "E3");
no_err("make room", cmd("dev rm z8"));

// ===== installing an image at run time =====================================
no_err("free a slot", cmd("dev rm n"));
let lm75b = [];
for l in LM75 { let c = l; c.replace("drv/lm75 ", "drv/lm75b "); lm75b.push(c); }
check("install lm75 under a new name", install(lm75b));
no_err("retire the old sensor device", cmd("dev rm temp"));
no_err("declare it again with the new image", cmd("dev add temp lm75b i2c0 48"));
out_is("it reads the sensor", cmd("io temp rd"), "250");
has("dev names the new driver", cmd("dev"), "temp lm75b val i2c0 48");

// ===== optional devices ====================================================
no_err("an absent optional device does not fail", cmd("dev add t5 lm75b i2c0 4C opt"));
has("it is listed as off", cmd("dev"), "t5 lm75b val i2c0 4C off");
out_is("using it reports a NACK", cmd("io t5 rd"), "!13");

// ===== cache invalidation ==================================================
no_err("delete the pcf8574 image", cmd("rm drv/pcf8574"));
out_is("its device can no longer load it", cmd("io out rd"), "!17");
check("a removed image is not listed", !body_of(cmd("drv")).contains("pcf8574"));
