# Makefile for ikOS. Compiles the kernel with the ik8b toolchain from the
# vendored submodule (tools/ikide).
#
#   make toolchain # build the ik8b compiler binary in the submodule (once)
#   make build     # compile the kernel to build/boot.hex
#   make run       # compile and simulate (LIMIT overrides the instruction cap)
#   make test      # run the Rhai test suite (tests/*.rhai) via the IDE runner
#   make drivers   # assemble the loadable drivers (*.s -> .ikd + install .sh)
#   make disks     # build the boot disks (build/disk.*, tests/devices/disk_*)
#   make docs      # build the HTML manual
#   make clean     # remove the compiled kernel images

.PHONY: all toolchain build run test drivers check-drivers disks check-disks docs clean

# Toolchain from the submodule.
IK8B                 = tools/ikide/tools/ik8b/ik8b
IKIDE                = tools/ikide
export IK8B_STD_PATH = tools/ikide/tools/ik8b/std
LIMIT               ?= 4000000

# Loadable drivers (tools/ikdasm.py) and the tests that embed their install lines.
DRIVERS      = $(wildcard drivers/ikd/*.s tests/ikd/*.s)
DRIVER_TESTS = tests/09_drivers.rhai

all: build

# Build the compiler binary inside the submodule (Docker; run once after clone).
toolchain:
	@$(MAKE) -C tools/ikide/tools/ik8b build

# Compile for size (-Os), then check that the compiler's statics stay below the
# kernel state that kernel/memory.ik places at BSS_BASE.
build:
	@mkdir -p build
	$(IK8B) build boot.ik -Os -o build/boot.hex --report > build/report.txt
	@cat build/report.txt
	@python3 tools/check_sram.py build/report.txt boot.ik

run:
	@mkdir -p build
	$(IK8B) run boot.ik -Os -o build/boot.hex --limit $(LIMIT)

# Run tests/*.rhai through the IDE's headless test runner, built from the
# vendored submodule, in the same rust:latest Docker as the rest of the project.
# The suite compiles boot.ik in-process, so no prior `make build` is needed.
test: check-drivers check-disks
	docker run --rm -v "$(CURDIR):/ikos" -w /ikos rust:latest \
	  bash -c "export PATH=/usr/local/cargo/bin:\$$PATH; \
	    cargo build --release --manifest-path $(IKIDE)/Cargo.toml --bin ikide; rc=\$$?; \
	    if [ \$$rc -eq 0 ]; then $(IKIDE)/target/release/ikide test . ; rc=\$$?; fi; \
	    chown -R \$$(id -u):\$$(id -g) $(IKIDE)/target 2>/dev/null || true; \
	    exit \$$rc"

# Reassemble every driver and refresh the install lines embedded in the tests.
drivers:
	python3 tools/ikdasm.py $(DRIVERS) $(addprefix --sync ,$(DRIVER_TESTS))

# Fail if a committed .ikd/.sh or an embedded install block is out of date.
check-drivers:
	python3 tools/ikdasm.py --check $(DRIVERS) $(addprefix --sync ,$(DRIVER_TESTS))

# Boot disks. disk/default.txt is the disk for the IDE (build/disk.rhai, an
# AT24C256 model to load on the breadboard; build/disk.bin, the raw image to
# program into a real chip; tests/devices/disk_default.rhai, the same disk for
# tests/16_devices.rhai). Each tests/disks/<name>.txt becomes
# tests/devices/disk_<name>.rhai; the manifests carry their @addr and @volid.
TEST_DISKS = $(basename $(notdir $(wildcard tests/disks/*.txt)))

disks:
	@mkdir -p build
	python3 tools/mkdisk.py disk/default.txt -o build/disk.bin --rhai build/disk.rhai
	python3 tools/mkdisk.py disk/default.txt --rhai tests/devices/disk_default.rhai
	@for d in $(TEST_DISKS); do \
	  python3 tools/mkdisk.py tests/disks/$$d.txt --rhai tests/devices/disk_$$d.rhai || exit 1; \
	done

check-disks:
	python3 tools/mkdisk.py --check disk/default.txt --rhai tests/devices/disk_default.rhai
	@for d in $(TEST_DISKS); do \
	  python3 tools/mkdisk.py --check tests/disks/$$d.txt --rhai tests/devices/disk_$$d.rhai || exit 1; \
	done

docs:
	@$(MAKE) -C docs html

clean:
	rm -rf build
