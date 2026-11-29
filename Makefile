#make install            # one-time: brew-install the whole toolchain
#make lint                # style lint (svlint)
#make format               # (no formatter wired up yet; see note below)
#make lint-synth           # synthesizability lint (Verilator, fast)
#make synth                # synthesis proof, no FPGA needed (Yosys)
#make sim                  # build + run a simulation (Verilator)
#make wave                 # open the last waveform dump (Surfer)
#make check                # lint + lint-synth + synth, all three gates
#make clean                # remove build artifacts
 
TOP   ?= tpu_core
SRC   ?= $(wildcard *.sv)
TB    ?= tb_$(TOP).cpp
VCD   ?= dump.vcd
 
.PHONY: install lint format lint-synth synth sim wave check clean
 
install:
	brew install verilator
	brew install svlint
	brew install yosys
	brew install surfer
	brew install icarus-verilog
	brew install sv2v
 
lint:
	svlint $(SRC)
 
format:
	@echo "No auto-formatter wired up (Verible's macOS tap is currently broken)."
	@echo "svlint is style-check only, not a formatter."
 
lint-synth:
	verilator --lint-only -Wall --top-module $(TOP) $(SRC)
 
synth:
	yosys -p "read_slang $(SRC); synth -top $(TOP)"
 
sim:
	verilator --cc --exe --build --trace -Wall --top-module $(TOP) $(SRC) $(TB)
	./obj_dir/V$(TOP)
 
wave:
	surfer $(VCD)
 
check: lint-synth synth
	@echo "Synthesizability checks passed for $(TOP)."
 
clean:
	rm -rf obj_dir *.vcd *.json