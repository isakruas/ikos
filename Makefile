# Makefile for ikOS. Compiles the kernel with the ik8b toolchain from the
# vendored submodule (tools/ikide).
#
#   make toolchain # build the ik8b compiler binary in the submodule (once)
#   make build     # compile the kernel to build/boot.hex
#   make run       # compile and simulate (LIMIT overrides the instruction cap)
#   make test      # run the Rhai test suite (tests/*.rhai) via the IDE runner
#   make drivers   # assemble the loadable drivers (*.s -> .ikd + install .sh)
#   make docs      # build the HTML manual
#   make clean     # remove the compiled kernel images

.PHONY: all toolchain build run test drivers check-drivers docs clean

# Toolchain from the submodule.
IK8B                 = tools/ikide/tools/ik8b/ik8b
IKIDE                = tools/ikide
export IK8B_STD_PATH = tools/ikide/tools/ik8b/std
LIMIT               ?= 4000000

# Loadable drivers (tools/ikdasm.py) and the tests that embed their install lines.
DRIVERS      = $(wildcard drivers/ikd/*.s tests/ikd/*.s)
DRIVER_TESTS = tests/09_drivers.rhai tests/10_drivers_signed.rhai tests/11_bus_faults.rhai

all: build

# Build the compiler binary inside the submodule (Docker; run once after clone).
toolchain:
	@$(MAKE) -C tools/ikide/tools/ik8b build

# Compile, then check that the compiler's statics stay below the kernel state
# that kernel/memory.ik places at 0x0340.
build:
	@mkdir -p build
	$(IK8B) build boot.ik -o build/boot.hex --report > build/report.txt
	@cat build/report.txt
	@python3 tools/check_sram.py build/report.txt boot.ik

run:
	@mkdir -p build
	$(IK8B) run boot.ik -o build/boot.hex --limit $(LIMIT)

# Run tests/*.rhai through the IDE's headless test runner, built from the
# vendored submodule, in the same rust:latest Docker as the rest of the project.
# The suite compiles boot.ik in-process, so no prior `make build` is needed.
test: check-drivers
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

docs:
	@$(MAKE) -C docs html

clean:
	rm -rf build
