// ikOS device I/O tests: the built-in bus and pin drivers through `io`.
//
// The boot disk (tests/disks/io.boot) declares uart0, i2c0, disk0 (at24),
// spi0, adc0 and gpio. Each driver is exercised against the IDE's models:
// the SPI echo slave, the AT24C256 boot disk, injected ADC levels and forced
// GPIO inputs, including the error paths (NACK, bad argument, held pins).

build("boot.ik");
load_device("tests/devices/disk_io.rhai");
load_device("spi_echo");        // SPI slave that returns mosi+1

set_adc(0, 512);
set_adc(3, 1023);

fn cmd(line) {
    uart_clear();
    uart_send(line);
    uart_byte(13);
    step_until_uart("$ ", 60000000);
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
fn has(name, raw, s)  { check(name, body_of(raw).contains(s)); }
fn no_err(name, raw)  { check(name, !body_of(raw).contains("?") && !body_of(raw).contains("!")); }

check("kernel reaches the shell prompt", step_until_uart("$ ", 80000000));

// ===== device table ========================================================
let devs = cmd("dev");
for d in ["uart0 uart chr 9600", "i2c0 i2c bus", "disk0 at24 blk i2c0 50", "spi0 spi bus", "adc0 adc pin", "gpio gpio pin"] {
    has("dev lists `" + d + "`", devs, d);
}

// ===== memory ==============================================================
no_err("poke a kernel scratch byte", cmd("poke 0332 41"));
out_is("peek reads it back", cmd("peek 0332"), "41");

// ===== spi =================================================================
out_is("spi_echo returns mosi+1", cmd("io spi0 rd 0x41"), "66");
out_is("0x00 -> 1", cmd("io spi0 rd 0"), "1");
spi_mosi();
no_err("wr sends without a result", cmd("io spi0 wr 0x41"));
check("MCU shifted 0x41 out on MOSI", spi_mosi().contains(0x41));
out_is("spi has no ctl", cmd("io spi0 ctl 0"), "!14");

// ===== i2c =================================================================
out_is("probe: the boot disk answers", cmd("io i2c0 ctl 0 0x50"), "1");
out_is("probe: nobody at 0x30", cmd("io i2c0 ctl 0 0x30"), "0");
out_is("write to an absent chip is a NACK", cmd("io i2c0 wr 0x30 1"), "!13");
out_is("read from an absent chip is a NACK", cmd("io i2c0 rd 0x30"), "!13");
check("a read from the disk returns a byte", body_of(cmd("io i2c0 rd 0x50")).len() > 0);

// ===== at24 through the device =============================================
no_err("write a byte at the end of the disk", cmd("io disk0 wr 0x7FF0 0xA5"));
out_is("read it back", cmd("io disk0 rd 0x7FF0"), "165");
out_is("the disk answers its probe", cmd("io disk0 ctl 0"), "1");

// ===== adc =================================================================
out_is("channel 0 reads the injected 512", cmd("io adc0 rd 0"), "512");
out_is("channel 3 reads full scale", cmd("io adc0 rd 3"), "1023");
out_is("an unconnected channel reads 0", cmd("io adc0 rd 1"), "0");
out_is("channel 8 does not exist", cmd("io adc0 rd 8"), "!15");

// ===== gpio ================================================================
// Pin numbers: port * 8 + bit, A = 0 .. D = 3 (atmega32: PINA 0x39, DDRA 0x3A,
// PORTA 0x3B; PINB 0x36 ...).
no_err("drive PA0 high", cmd("io gpio wr 0 1"));
check("PORTA bit 0 is set", pin(0x3B, 0));
check("DDRA bit 0 is an output", pin(0x3A, 0));
no_err("toggle PA0", cmd("io gpio ctl 3 0"));
check("PORTA bit 0 is clear", !pin(0x3B, 0));
no_err("PB0 as input", cmd("io gpio ctl 0 8"));
set_pin(0x36, 0, true);
out_is("PB0 reads the forced high level", cmd("io gpio rd 8"), "1");
set_pin(0x36, 0, false);
out_is("PB0 reads low", cmd("io gpio rd 8"), "0");
out_is("PD1 (TXD) is held by uart0", cmd("io gpio wr 25 1"), "!16");
out_is("PC0 (SCL) is held by i2c0", cmd("io gpio rd 16"), "!16");
out_is("PB7 (SCK) is held by spi0", cmd("io gpio ctl 2 15"), "!16");
out_is("pin 40 does not exist", cmd("io gpio rd 40"), "!15");

// ===== chr devices: redirect and locks =====================================
let r = cmd("say hello >@uart0");
check("say >@uart0 writes to the USART", r.contains("hello"));
no_err("lock the console uart", cmd("io uart0 lock"));
no_err("the owner keeps using it", cmd("say still here"));
no_err("unlock it", cmd("io uart0 unlock"));
out_is("uart0 has nothing waiting", cmd("io uart0 ctl 0"), "0");

// ===== shell-level errors ==================================================
out_is("unknown device", cmd("io nope rd 0"), "?");
out_is("unknown operation", cmd("io adc0 zap 0"), "?");
out_is("missing operation", cmd("io adc0"), "?");
out_is("redirect to an unknown device", cmd("say x >@nope"), "?");
