// Test fixture (Apache-2.0, derived from ikide assets/devices/at24c256.rhai):
// an AT24C256 whose upper array (word addresses 0x0400 and above, where ikOS
// keeps file data on the external volume) no longer accepts writes. Address
// and word-address bytes are ACKed everywhere; a data byte aimed at the failed
// region is NACKed and not stored. Reads work everywhere.
fn meta() { #{ name: "AT24C256 EEPROM 0x51 (failed upper array)", bus: "i2c", address: 0x51 } }

fn init() {
    let m = blob();
    m.pad(32768, 0xFF);
    #{ ptr: 0, mem: m, need: 0, wrote: false, busy: 0 }
}

fn i2c_address(addr, read) {
    if addr != 0x51 || this.busy > 0 {
        return false;
    }
    if !read {
        this.need = 2;
        this.ptr = 0;
    }
    true
}

fn i2c_write(byte) {
    if this.need > 0 {
        this.ptr = ((this.ptr << 8) | byte) & 0x7FFF;
        this.need -= 1;
        return true;
    }
    if this.ptr >= 0x0400 {
        return false;                  // failed cell: NACK, nothing stored
    }
    this.mem[this.ptr] = byte;
    this.wrote = true;
    let page = this.ptr - (this.ptr % 64);
    this.ptr = page + ((this.ptr + 1) % 64);
    true
}

fn i2c_read(last) {
    let v = this.mem[this.ptr];
    this.ptr = (this.ptr + 1) % 32768;
    v
}

fn i2c_stop() {
    if this.wrote {
        this.wrote = false;
        this.busy = 40000;
    }
}

fn tick(cycles) {
    if this.busy > 0 {
        this.busy = if cycles >= this.busy { 0 } else { this.busy - cycles };
    }
}
