# ModelSim simulation script — ALL RTL unit & top-level testbenches (Pure Verilog-2001)
# Run from repository root:
#   vsim -c -do tb/run_modelsim.do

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
    tb/tb_weight_rom.v \
    tb/tb_mac_unit.v \
    tb/tb_convolution.v \
    tb/tb_relu.v \
    tb/tb_max_pool.v \
    tb/tb_fully_connected.v \
    tb/tb_argmax.v \
    tb/tb_cnn_top.v

foreach tb {tb_weight_rom tb_mac_unit tb_convolution tb_relu tb_max_pool tb_fully_connected tb_argmax tb_cnn_top} {
    puts "\n================ RUNNING $tb ================"
    vsim -c work.$tb -do "run -all; quit -f"
}
