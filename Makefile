#   make install            # one-time: brew-install the whole toolchain
#   make lint                # style lint (Verible)
#   make format               # auto-format in place (Verible)
#   make lint-synth           # synthesizability lint (Verilator, fast)
#   make synth                # synthesis proof, no FPGA needed (Yosys)
#   make sim                  # build + run a simulation (Verilator)
#   make wave                 # open the last waveform dump (GTKWave)
#   make check                # lint + lint-synth + synth, all three gates
#   make clean                # remove build artifacts

 
TOP   ?= tpu_core
SRC   ?= $(wildcard *.sv)
TB    ?= tb_$(TOP).cpp
VCD   ?= dump.vcd
 
.PHONY: install lint format lint-synth synth sim wave check clean
 
install:
	brew install verilator
	brew tap google/verible
	brew install verible
	brew install yosys
	brew install --cask gtkwave
	brew install icarus-verilog
	brew install sv2v
 
lint:
	verible-verilog-lint $(SRC)
 
format:
	verible-verilog-format --inplace $(SRC)
 
lint-synth:
	verilator --lint-only -Wall --top-module $(TOP) $(SRC)
 
synth:
	yosys -p "read_slang $(SRC); synth -top $(TOP)"
 
sim:
	verilator --cc --exe --build --trace -Wall --top-module $(TOP) $(SRC) $(TB)
	./obj_dir/V$(TOP)
 
wave:
	gtkwave $(VCD)
 
check: lint-synth synth
	@echo "Synthesizability checks passed for $(TOP)."
 
clean:
	rm -rf obj_dir *.vcd *.json
