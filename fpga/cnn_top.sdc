# Timing constraint: 10 MHz target clock (100 ns period)
create_clock -name clk -period 100.000 [get_ports {clk}]
derive_clock_uncertainty
