# ModelSim GUI script — compiles all Verilog-2001 RTL & opens tb_cnn_top waveform
# Run from repository root:
#   vsim -do tb/open_modelsim_gui.do

if {[file exists work]} {
    vdel -lib work -all
}
vlib work
vmap work work

vlog -vlog01compat \
    src/weight_rom.v \
    src/mac_unit.v \
    src/convolution.v \
    src/relu.v \
    src/max_pool.v \
    src/fully_connected.v \
    src/argmax.v \
    src/cnn_top.v \
    tb/tb_cnn_top.v

vsim -voptargs=+acc work.tb_cnn_top

# Add key top-level & FSM signals to Wave window
add wave -divider "Clock & Reset"
add wave /tb_cnn_top/clk
add wave /tb_cnn_top/rst_n
add wave -divider "Input Interface"
add wave /tb_cnn_top/start
add wave /tb_cnn_top/pixel_valid
add wave /tb_cnn_top/pixel_ready
add wave -radix decimal /tb_cnn_top/pixel_data
add wave -radix unsigned /tb_cnn_top/pixel_index
add wave -divider "Internal FSM & Shared MAC"
add wave -radix unsigned /tb_cnn_top/dut/state
add wave /tb_cnn_top/dut/fc_mac_select
add wave -divider "Output Interface"
add wave /tb_cnn_top/done
add wave -radix unsigned /tb_cnn_top/class_out

# Run full 360-image regression and zoom to first inference (~0 - 120 us)
run -all
wave zoom range 0us 120us
