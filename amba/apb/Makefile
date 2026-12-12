# VLSIZEN - APB episode
#   make sim    compile + run testbench (fails if any test fails)
#   make waves  open GTKWave with saved signal view
#   make lint   Verilator lint on the RTL
#   make clean  remove generated files

RTL  = rtl/apb_slave.sv
TB   = tb/tb_apb_slave.sv
TOP  = apb_slave
SIM  = apb_sim
VCD  = apb_waves.vcd

.PHONY: all sim waves lint clean

all: lint sim

sim:
	iverilog -g2012 -o $(SIM) $(RTL) $(TB)
	vvp $(SIM) | tee sim.log
	@grep -q "ALL TESTS PASSED" sim.log

waves: $(VCD)
	gtkwave $(VCD) apb_waves.gtkw &

$(VCD):
	$(MAKE) sim

lint:
	verilator --lint-only -Wall --top-module $(TOP) $(RTL)

clean:
	rm -f $(SIM) $(VCD) sim.log
