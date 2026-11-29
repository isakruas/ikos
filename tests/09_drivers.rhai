// ikOS loadable-driver tests.
//
// Installs IKD driver images on the external I2C EEPROM volume over the serial
// console (`hex`), then loads and runs them on demand (`io`, `drv`) against the
// IDE's LM75 and PCF8574 device models. Covers the LRU slot cache, per-driver
// data, the fallback to the root volume, image validation and every class of
// interpreter fault the kernel must contain.
//
// The install lines between the ikdasm markers are generated from
// drivers/ikd/*.s and tests/ikd/*.s by `tools/ikdasm.py --sync`; do not edit
// them by hand.

build("boot.ik");
load_device("at24c256");        // external EEPROM volume (device 2) at 0x50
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

fn has(name, raw, s)     { check(name, body_of(raw).contains(s)); }
fn not_has(name, raw, s) { check(name, !body_of(raw).contains(s)); }
fn no_err(name, raw)     { check(name, !body_of(raw).contains("?") && !body_of(raw).contains("!")); }
fn out_is(name, raw, s) {
    let b = body_of(raw);
    if b != s { log(name + ": got `" + b + "`, want `" + s + "`"); }
    check(name, b == s);
}

fn install(lines) {
    let ok = true;
    for l in lines {
        if body_of(cmd(l)) != "" { ok = false; }
    }
    ok
}

// ikdasm:begin drivers/ikd/lm75.sh
let LM75 = [
    "hex drv/lm75 494B44017F80FF0059FF0000300001082379019030020118",
    "hex drv/lm75 237901003002012823793000011023790191300201402379",
    "hex drv/lm75 300330043001010719091E0101181607020080152142012D",
    "hex drv/lm75 30090100091107010119300A012E3009010115010512300A",
    "hex drv/lm75 010A30090030000108237901903002011823790101300201",
    "hex drv/lm75 282379033002012823793001001B217D24300F",
];
// ikdasm:end
// ikdasm:begin drivers/ikd/pcf8574.sh
let PCF8574 = [
    "hex drv/pcf8574 494B44014D09001F0432010001FF200503300001082347",
    "hex drv/pcf8574 0140300201182347073002012823473001060000300001",
    "hex drv/pcf8574 0823470141300201402347300430010001010301071518",
    "hex drv/pcf8574 04214105001620051A05001520051B214B24300F",
];
// ikdasm:end
// ikdasm:begin tests/ikd/spin.sh
let SPIN = [
    "hex drv/spin 494B440102C1FF00FFFF00002000",
];
// ikdasm:end
// ikdasm:begin tests/ikd/sp.sh
let SP = [
    "hex drv/sp 494B44010916FF0700FF0000015D01003007001000",
];
// ikdasm:end
// ikdasm:begin tests/ikd/nap.sh
let NAP = [
    "hex drv/nap 494B4401052AFF00FFFF00000132300800",
];
// ikdasm:end

check("kernel reaches the shell prompt", step_until_uart("$ ", 40000000));

// ===== nothing installed yet ================================================
out_is("no resident drivers at boot", cmd("drv"), "");
out_is("io on a missing driver errors", cmd("io lm75 r"), "?");
out_is("drv ld on a missing driver errors", cmd("drv ld lm75"), "?");

// ===== install on the external EEPROM =======================================
no_err("mountpoint", cmd("mkd ext"));
no_err("mount the external EEPROM", cmd("mnt 2 ext"));
no_err("driver directory", cmd("mkd ext/drv"));
no_err("install scripts write to drv/ under the cwd", cmd("cd ext"));
check("install lm75 with hex lines", install(LM75));
check("install pcf8574 with hex lines", install(PCF8574));
no_err("back to the root", cmd("cd /"));
has("images are files under drv", cmd("ls ext/drv"), "lm75");

// ===== load on demand =======================================================
out_is("io loads lm75 and reads the sensor", cmd("io lm75 r"), "25.0");
out_is("lm75 is resident after first use", cmd("drv"), "0 lm75 127");
out_is("second read runs from the cache", cmd("io lm75 r"), "25.0");
out_is("lm75 config write prints nothing", cmd("io lm75 w 0"), "");
out_is("op the driver does not provide errors", cmd("io lm75 i"), "?");
out_is("unknown op letter errors", cmd("io lm75 x"), "?");
out_is("io without an op errors", cmd("io lm75"), "?");

out_is("pcf8574 init drives the port high", cmd("io pcf8574 r"), "255");
out_is("both drivers resident", cmd("drv"), "0 lm75 127\n1 pcf8574 77");
out_is("write the port (hex argument)", cmd("io pcf8574 w 0x5A"), "");
out_is("read back the written value", cmd("io pcf8574 r"), "90");
out_is("ctl sets one pin from driver data", cmd("io pcf8574 c 0 1"), "");
out_is("pin 0 is high", cmd("io pcf8574 r"), "91");
out_is("ctl clears one pin", cmd("io pcf8574 c 6 0"), "");
out_is("pin 6 is low", cmd("io pcf8574 r"), "27");
no_err("set a variable", cmd("set p 15"));
out_is("write with a $variable argument", cmd("io pcf8574 w $p"), "");
out_is("port follows the variable", cmd("io pcf8574 r"), "15");

// ===== drivers load without the volume being mounted =========================
no_err("unmount the external EEPROM", cmd("umnt ext"));
no_err("unload lm75", cmd("drv ul lm75"));
out_is("lm75 left the cache", cmd("drv"), "1 pcf8574 77");
out_is("unloading it again errors", cmd("drv ul lm75"), "?");
out_is("lm75 reloads from the unmounted EEPROM", cmd("io lm75 r"), "25.0");
out_is("reload took the free slot", cmd("drv"), "0 lm75 127\n1 pcf8574 77");
no_err("mount the external EEPROM again", cmd("mnt 2 ext"));

// ===== faults are contained =================================================
no_err("cd to the external volume", cmd("cd ext"));
check("install spin", install(SPIN));
check("install sp", install(SP));
no_err("back to the root (2)", cmd("cd /"));
out_is("operand stack underflow is fault 2", cmd("io sp r"), "!2");
out_is("loading sp evicted the least recently used driver", cmd("drv"), "0 lm75 127\n1 sp 9");
out_is("writing SPL is refused (fault 6)", cmd("io sp w"), "!6");
out_is("endless loop stops at the budget (fault 5)", cmd("io spin r"), "!5");
out_is("spin evicted lm75, not the newer sp", cmd("drv"), "0 spin 2\n1 sp 9");
out_is("shell still works after faults", cmd("say alive"), "alive");
out_is("pcf8574 reloads and its init runs again", cmd("io pcf8574 r"), "255");
out_is("pcf8574 took the slot of sp", cmd("drv"), "0 spin 2\n1 pcf8574 77");

// ===== image validation =====================================================
no_err("unload everything", cmd("drv ul spin"));
no_err("unload everything (2)", cmd("drv ul pcf8574"));
out_is("corrupt CRC byte", cmd("hex ext/drv/bad 494B440102C0FF00FFFF00002000"), "");
out_is("image with a bad CRC is rejected", cmd("drv ld bad"), "?");
out_is("entry past the code", cmd("hex ext/drv/bad2 494B440102C105FFFFFF00002000"), "");
out_is("image with an entry outside the code is rejected", cmd("drv ld bad2"), "?");
out_is("truncated image", cmd("hex ext/drv/bad3 494B44010A"), "");
out_is("truncated image is rejected", cmd("drv ld bad3"), "?");
out_is("rejected images take no slot", cmd("drv"), "");
out_is("drv with an unknown verb errors", cmd("drv xx lm75"), "?");
out_is("drv ld without a name errors", cmd("drv ld"), "?");

// ===== fallback to the root volume ==========================================
no_err("root driver directory", cmd("mkd drv"));
no_err("copy spin to the root volume", cmd("cp ext/drv/spin drv"));
no_err("remove it from the external volume", cmd("rm ext/drv/spin"));
no_err("load from the root volume", cmd("drv ld spin"));
out_is("spin is resident", cmd("drv"), "0 spin 2");

// ===== one op at a time =====================================================
// A background job sleeps inside the `nap` driver; while it does, the shell
// must not run another op or replace a slot.
no_err("cd to the external volume (3)", cmd("cd ext"));
check("install nap", install(NAP));
no_err("back to the root (3)", cmd("cd /"));
no_err("job that sleeps inside a driver", cmd("say io nap r > ext/job"));
no_err("start it in the background", cmd("run ext/job &"));
out_is("nap is resident while it sleeps", cmd("drv"), "0 spin 2\n1 nap 5");
out_is("a second op is refused while one runs", cmd("io spin r"), "!10");
out_is("loading another driver is refused", cmd("io lm75 r"), "!10");
out_is("unloading is refused", cmd("drv ul nap"), "?");
no_err("let the job finish", cmd("slp 80"));
let ps = body_of(cmd("ps"));
check("the job has exited (only the shell is listed)", ps.starts_with("0 X ") && !ps.contains("\n"));
no_err("unload nap afterwards", cmd("drv ul nap"));
out_is("drivers run again", cmd("io lm75 r"), "25.0");

// ===== hex argument checking ================================================
out_is("hex without data errors", cmd("hex f"), "?");
out_is("hex with an odd digit count errors", cmd("hex f 123"), "?");
out_is("hex with a non-hex digit errors", cmd("hex f 4G"), "?");
out_is("rejected hex creates no file", cmd("cat f"), "?");
out_is("hex accepts spaced pairs", cmd("hex f 68   69"), "");
out_is("hex appends", cmd("hex f 21"), "");
out_is("bytes landed in order", cmd("cat f"), "hi!");
out_is("hex onto a directory errors", cmd("hex drv 41"), "?");
