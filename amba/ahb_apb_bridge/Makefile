# VLSIZEN - AHB-to-APB bridge
#   make sim | make waves | make lint | make clean
RTL = rtl/ahb_apb_bridge.sv rtl/apb_bus.sv rtl/apb_slave.sv rtl/ahb_bus.sv rtl/ahb_slave.sv rtl/ahb_default_slave.sv
TB  = tb/tb_ahb_apb_bridge.sv
VCD = ahb_apb_bridge.vcd

.PHONY: all sim waves lint clean
all: lint sim

sim:
	iverilog -g2012 -o bridge_sim $(RTL) $(TB)
	vvp bridge_sim | tee sim.log
	@grep -q "ALL TESTS PASSED" sim.log

waves: $(VCD)
	gtkwave $(VCD) ahb_apb_bridge.gtkw &

$(VCD):
	$(MAKE) sim

lint:
	verilator --lint-only -Wall --top-module ahb_apb_bridge rtl/ahb_apb_bridge.sv
	verilator --lint-only -Wall --top-module apb_bus rtl/apb_bus.sv
	verilator --lint-only -Wall --top-module apb_slave rtl/apb_slave.sv
	verilator --lint-only -Wall --top-module ahb_slave rtl/ahb_slave.sv
	verilator --lint-only -Wall --top-module ahb_default_slave rtl/ahb_default_slave.sv
	verilator --lint-only -Wall --top-module ahb_bus rtl/ahb_bus.sv

clean:
	rm -f bridge_sim $(VCD) sim.log
