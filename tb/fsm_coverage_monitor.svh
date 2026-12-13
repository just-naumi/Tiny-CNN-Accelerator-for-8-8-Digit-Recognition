reg [4:0]  fsm_top_states;
reg [5:0]  fsm_conv_states;
reg [1:0]  fsm_pool_states;
reg [7:0]  fsm_fc_states;
reg [2:0]  fsm_argmax_states;

reg [24:0] fsm_top_trans;
reg [35:0] fsm_conv_trans;
reg [3:0]  fsm_pool_trans;
reg [63:0] fsm_fc_trans;
reg [8:0]  fsm_argmax_trans;

reg [24:0] exp_top_trans;
reg [35:0] exp_conv_trans;
reg [3:0]  exp_pool_trans;
reg [63:0] exp_fc_trans;
reg [8:0]  exp_argmax_trans;

reg fsm_prev_valid;

reg [2:0] fsm_prev_top;
reg [2:0] fsm_prev_conv;
reg       fsm_prev_pool;
reg [2:0] fsm_prev_fc;
reg [1:0] fsm_prev_argmax;

integer fsm_invalid_states;

function integer fsm_count_bits;
    input [63:0] value;
    integer idx;
    begin
        fsm_count_bits = 0;
        for (idx = 0; idx < 64; idx = idx + 1)
            if (value[idx])
                fsm_count_bits = fsm_count_bits + 1;
    end
endfunction

initial begin
    fsm_top_states = 0;
    fsm_conv_states = 0;
    fsm_pool_states = 0;
    fsm_fc_states = 0;
    fsm_argmax_states = 0;

    fsm_top_trans = 0;
    fsm_conv_trans = 0;
    fsm_pool_trans = 0;
    fsm_fc_trans = 0;
    fsm_argmax_trans = 0;

    fsm_prev_valid = 0;
    fsm_invalid_states = 0;

    // CNN TOP: 8 nominal transitions
    exp_top_trans = 0;
    exp_top_trans[0]  = 1; // IDLE -> IDLE
    exp_top_trans[1]  = 1; // IDLE -> LOAD_IMAGE
    exp_top_trans[6]  = 1; // LOAD_IMAGE -> LOAD_IMAGE
    exp_top_trans[7]  = 1; // LOAD_IMAGE -> START_PIPELINE
    exp_top_trans[13] = 1; // START_PIPELINE -> RUN_CNN
    exp_top_trans[18] = 1; // RUN_CNN -> RUN_CNN
    exp_top_trans[19] = 1; // RUN_CNN -> DONE
    exp_top_trans[20] = 1; // DONE -> IDLE

    // CONVOLUTION: 8 nominal transitions
    exp_conv_trans = 0;
    exp_conv_trans[0]  = 1; // IDLE -> IDLE
    exp_conv_trans[1]  = 1; // IDLE -> BIAS_LOAD
    exp_conv_trans[8]  = 1; // BIAS_LOAD -> MAC_EXEC
    exp_conv_trans[14] = 1; // MAC_EXEC -> MAC_EXEC
    exp_conv_trans[15] = 1; // MAC_EXEC -> OUTPUT
    exp_conv_trans[22] = 1; // OUTPUT -> NEXT_PIXEL
    exp_conv_trans[25] = 1; // NEXT_PIXEL -> BIAS_LOAD
    exp_conv_trans[29] = 1; // NEXT_PIXEL -> DONE
    exp_conv_trans[30] = 1; // DONE -> IDLE

    // MAXPOOL: 4 transitions
    exp_pool_trans = 0;
    exp_pool_trans[0] = 1; // COLLECT -> COLLECT
    exp_pool_trans[1] = 1; // COLLECT -> POOL
    exp_pool_trans[2] = 1; // POOL -> COLLECT
    exp_pool_trans[3] = 1; // POOL -> POOL

    // FULLY CONNECTED: 12 nominal transitions
    exp_fc_trans = 0;
    exp_fc_trans[0]  = 1; // IDLE -> IDLE
    exp_fc_trans[1]  = 1; // IDLE -> LOAD_FEATURES
    exp_fc_trans[9]  = 1; // LOAD_FEATURES -> LOAD_FEATURES
    exp_fc_trans[10] = 1; // LOAD_FEATURES -> BIAS_LOAD
    exp_fc_trans[19] = 1; // BIAS_LOAD -> MAC_EXEC
    exp_fc_trans[27] = 1; // MAC_EXEC -> MAC_EXEC
    exp_fc_trans[28] = 1; // MAC_EXEC -> STORE_SCORE
    exp_fc_trans[37] = 1; // STORE_SCORE -> NEXT_CLASS
    exp_fc_trans[42] = 1; // NEXT_CLASS -> BIAS_LOAD
    exp_fc_trans[46] = 1; // NEXT_CLASS -> OUTPUT
    exp_fc_trans[54] = 1; // OUTPUT -> OUTPUT
    exp_fc_trans[55] = 1; // OUTPUT -> DONE
    exp_fc_trans[56] = 1; // DONE -> IDLE

    // ARGMAX: 5 transitions
    exp_argmax_trans = 0;
    exp_argmax_trans[0] = 1; // IDLE -> IDLE
    exp_argmax_trans[1] = 1; // IDLE -> COLLECT
    exp_argmax_trans[4] = 1; // COLLECT -> COLLECT
    exp_argmax_trans[5] = 1; // COLLECT -> DONE
    exp_argmax_trans[6] = 1; // DONE -> IDLE
end

always @(posedge clk) begin

    if (!rst_n) begin
        fsm_prev_valid = 0;
    end

    else begin

        // CNN TOP
        if (dut.state <= 3'd4) begin
            fsm_top_states[dut.state] = 1'b1;

            if (fsm_prev_valid &&
                fsm_prev_top <= 3'd4)
                fsm_top_trans[fsm_prev_top * 5 + dut.state] = 1'b1;
        end
        else fsm_invalid_states = fsm_invalid_states + 1;

        // CONVOLUTION
        if (dut.u_convolution.state <= 3'd5) begin
            fsm_conv_states[dut.u_convolution.state] = 1'b1;

            if (fsm_prev_valid &&
                fsm_prev_conv <= 3'd5)
                fsm_conv_trans[
                    fsm_prev_conv * 6 + dut.u_convolution.state
                ] = 1'b1;
        end
        else fsm_invalid_states = fsm_invalid_states + 1;

        // MAXPOOL
        if (dut.u_max_pool.state <= 1'b1) begin
            fsm_pool_states[dut.u_max_pool.state] = 1'b1;

            if (fsm_prev_valid)
                fsm_pool_trans[
                    fsm_prev_pool * 2 + dut.u_max_pool.state
                ] = 1'b1;
        end
        else fsm_invalid_states = fsm_invalid_states + 1;

        // FULLY CONNECTED
        if (dut.u_fully_connected.state <= 3'd7) begin
            fsm_fc_states[dut.u_fully_connected.state] = 1'b1;

            if (fsm_prev_valid &&
                fsm_prev_fc <= 3'd7)
                fsm_fc_trans[
                    fsm_prev_fc * 8 + dut.u_fully_connected.state
                ] = 1'b1;
        end
        else fsm_invalid_states = fsm_invalid_states + 1;

        // ARGMAX
        if (dut.u_argmax.state <= 2'd2) begin
            fsm_argmax_states[dut.u_argmax.state] = 1'b1;

            if (fsm_prev_valid &&
                fsm_prev_argmax <= 2'd2)
                fsm_argmax_trans[
                    fsm_prev_argmax * 3 + dut.u_argmax.state
                ] = 1'b1;
        end
        else fsm_invalid_states = fsm_invalid_states + 1;

        fsm_prev_top = dut.state;
        fsm_prev_conv = dut.u_convolution.state;
        fsm_prev_pool = dut.u_max_pool.state;
        fsm_prev_fc = dut.u_fully_connected.state;
        fsm_prev_argmax = dut.u_argmax.state;

        fsm_prev_valid = 1;
    end
end

task report_fsm_coverage;
begin

    $display("");
    $display("================================================");
    $display("             FSM COVERAGE REPORT");
    $display("================================================");

    $display(
        "CNN TOP       : States %0d/5 | Transitions %0d/8",
        fsm_count_bits(fsm_top_states),
        fsm_count_bits(fsm_top_trans & exp_top_trans)
    );

    $display(
        "CONVOLUTION   : States %0d/6 | Transitions %0d/9",
        fsm_count_bits(fsm_conv_states),
        fsm_count_bits(fsm_conv_trans & exp_conv_trans)
    );

    $display(
        "MAXPOOL       : States %0d/2 | Transitions %0d/4",
        fsm_count_bits(fsm_pool_states),
        fsm_count_bits(fsm_pool_trans & exp_pool_trans)
    );

    $display(
        "FULLY CONNECTED: States %0d/8 | Transitions %0d/13",
        fsm_count_bits(fsm_fc_states),
        fsm_count_bits(fsm_fc_trans & exp_fc_trans)
    );

    $display(
        "ARGMAX        : States %0d/3 | Transitions %0d/5",
        fsm_count_bits(fsm_argmax_states),
        fsm_count_bits(fsm_argmax_trans & exp_argmax_trans)
    );

    $display(
        "TOTAL STATES  : %0d/24",
        fsm_count_bits(fsm_top_states) +
        fsm_count_bits(fsm_conv_states) +
        fsm_count_bits(fsm_pool_states) +
        fsm_count_bits(fsm_fc_states) +
        fsm_count_bits(fsm_argmax_states)
    );

    $display("Invalid state samples: %0d", fsm_invalid_states);

    if (fsm_top_states !== 5'b11111 ||
        fsm_conv_states !== 6'b111111 ||
        fsm_pool_states !== 2'b11 ||
        fsm_fc_states !== 8'hFF ||
        fsm_argmax_states !== 3'b111)
        errors = errors + 1;

    if ((fsm_top_trans & exp_top_trans) !== exp_top_trans)
        errors = errors + 1;

    if ((fsm_conv_trans & exp_conv_trans) !== exp_conv_trans)
        errors = errors + 1;

    if ((fsm_pool_trans & exp_pool_trans) !== exp_pool_trans)
        errors = errors + 1;

    if ((fsm_fc_trans & exp_fc_trans) !== exp_fc_trans)
        errors = errors + 1;

    if ((fsm_argmax_trans & exp_argmax_trans) !== exp_argmax_trans)
        errors = errors + 1;

    if (fsm_invalid_states != 0)
        errors = errors + 1;

    if (errors == 0)
        $display("FSM COVERAGE CHECK: PASS");
    else
        $display("FSM COVERAGE CHECK: FAIL");

end
endtask
