# VLSIZEN - AHB episode (Part 1)
#   make sim    compile + run testbench (fails if any test fails)
#   make waves  open GTKWave with saved signal view
#   make lint   Verilator lint on the RTL
#   make clean  remove generated files

RTL  = rtl/ahb_slave.sv
TB   = tb/tb_ahb_slave.sv
TOP  = ahb_slave
SIM  = ahb_sim
VCD  = ahb_waves.vcd

.PHONY: all sim waves lint clean

all: lint sim

sim:
	iverilog -g2012 -o $(SIM) $(RTL) $(TB)
	vvp $(SIM) | tee sim.log
	@grep -q "ALL TESTS PASSED" sim.log

waves: $(VCD)
	gtkwave $(VCD) ahb_waves.gtkw &

$(VCD):
	$(MAKE) sim

lint:
	verilator --lint-only -Wall --top-module $(TOP) $(RTL)

clean:
	rm -f $(SIM) $(VCD) sim.log
