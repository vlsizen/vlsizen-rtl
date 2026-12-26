# VLSIZEN - AHB episode, Part 2
#   make sim | make waves | make lint | make clean
RTL = rtl/ahb_slave.sv rtl/ahb_burst_addr.sv rtl/ahb_default_slave.sv rtl/ahb_bus.sv
TB  = tb/tb_ahb_part2.sv
VCD = ahb_part2.vcd

.PHONY: all sim waves lint clean
all: lint sim

sim:
	iverilog -g2012 -o ahb_part2_sim $(RTL) $(TB)
	vvp ahb_part2_sim | tee sim.log
	@grep -q "ALL TESTS PASSED" sim.log

waves: $(VCD)
	gtkwave $(VCD) ahb_part2.gtkw &

$(VCD):
	$(MAKE) sim

lint:
	verilator --lint-only -Wall --top-module ahb_slave rtl/ahb_slave.sv
	verilator --lint-only -Wall --top-module ahb_burst_addr rtl/ahb_burst_addr.sv
	verilator --lint-only -Wall --top-module ahb_default_slave rtl/ahb_default_slave.sv
	verilator --lint-only -Wall --top-module ahb_bus rtl/ahb_bus.sv

clean:
	rm -f ahb_part2_sim $(VCD) sim.log
