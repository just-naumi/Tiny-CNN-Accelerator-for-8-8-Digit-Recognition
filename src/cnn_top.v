`timescale 1ns/1ps

// ============================================================
// Module : cnn_top
// Lang   : Pure Verilog-2001 (Synthesizable, Portable Core)
// Purpose: Area-optimized Tiny CNN Accelerator for 8x8 digit
//          recognition (classes 0-9).
//          Pipeline: Conv(3x3,2) -> ReLU+Requant -> MaxPool(2x2)
//                    -> Flatten(18) -> FC(18->10) -> Argmax
// Area   : - Single shared 8x8->32 MAC unit (Conv & FC)
//          - Hardwired constant weight ROM (no SRAM / $readmemh)
//          - Streaming FC -> Argmax (eliminates 320-FF score buffer)
//          - Shift-add address generation (no address multipliers)
//          - Zero vendor primitives (runs unchanged on ModelSim,
//            Quartus FPGA, and LibreLane Sky130 ASIC)
// ============================================================
module cnn_top (
    input  wire              clk,
    input  wire              rst_n,

    input  wire              start,
    input  wire              pixel_valid,
    output reg               pixel_ready,
    input  wire signed [7:0] pixel_data,
    input  wire        [5:0] pixel_index,

    output wire              done,
    output wire        [3:0] class_out
);

    // ========================================================
    // Top-Level FSM
    // ========================================================
    localparam [2:0] STATE_IDLE           = 3'd0;
    localparam [2:0] STATE_LOAD_IMAGE     = 3'd1;
    localparam [2:0] STATE_START_PIPELINE = 3'd2;
    localparam [2:0] STATE_RUN_CNN        = 3'd3;
    localparam [2:0] STATE_DONE           = 3'd4;

    reg [2:0] state;

    // Input image buffer (64 x INT8 = 512 flip-flops)
    reg signed [7:0] pixel_buffer [0:63];
    reg [6:0] pixel_count;

    // Shared MAC arbitration (0 = Conv, 1 = FC)
    reg fc_mac_select;

    // Pipeline control signals
    wire conv_start;
    wire fc_start;
    wire argmax_start;
    wire conv_done;
    wire fc_done;
    wire argmax_done;

    // Convolution signals
    wire [5:0]         conv_pixel_addr;
    wire signed [7:0]  conv_pixel_data;
    wire [4:0]         conv_w_addr;
    wire signed [7:0]  conv_w_data;
    wire               conv_b_addr;
    wire signed [31:0] conv_b_data;
    wire               conv_mac_en;
    wire               conv_mac_acc_load;
    wire signed [31:0] conv_mac_acc_load_data;
    wire signed [7:0]  conv_mac_operand_a;
    wire signed [7:0]  conv_mac_operand_b;
    wire               conv_out_valid;
    wire               conv_out_ready;
    wire [6:0]         conv_out_index;
    wire signed [31:0] conv_out_data;

    // ReLU signals
    wire               relu_out_valid;
    wire               relu_out_ready;
    wire signed [7:0]  relu_out_data;
    wire [6:0]         relu_out_index;

    // MaxPool signals
    wire               pool_out_valid;
    wire               pool_out_ready;
    wire signed [7:0]  pool_out_data;
    wire [4:0]         pool_out_index;

    // Fully Connected signals
    wire               fc_score_valid;
    wire               fc_score_ready;
    wire signed [31:0] fc_score_data;
    wire [3:0]         fc_score_index;
    wire [7:0]         fc_w_addr;
    wire signed [7:0]  fc_w_data;
    wire [3:0]         fc_b_addr;
    wire signed [31:0] fc_b_data;
    wire               fc_mac_acc_load;
    wire               fc_mac_en;
    wire signed [31:0] fc_mac_acc_in;
    wire signed [7:0]  fc_mac_operand_a;
    wire signed [7:0]  fc_mac_operand_b;

    // Shared MAC mux signals
    wire               mac_acc_load;
    wire               mac_en;
    wire signed [31:0] mac_acc_load_data;
    wire signed [7:0]  mac_operand_a;
    wire signed [7:0]  mac_operand_b;
    wire signed [31:0] mac_acc_out;

    // ========================================================
    // Hardwired Constant Weight ROM
    // ========================================================
    weight_rom u_weight_rom (
        .conv_w_addr (conv_w_addr),
        .conv_w_data (conv_w_data),
        .conv_b_addr (conv_b_addr),
        .conv_b_data (conv_b_data),
        .fc_w_addr   (fc_w_addr),
        .fc_w_data   (fc_w_data),
        .fc_b_addr   (fc_b_addr),
        .fc_b_data   (fc_b_data)
    );

    // ========================================================
    // Shared MAC Unit (Conv <-> FC time-multiplexed)
    // ========================================================
    assign mac_acc_load      = fc_mac_select ? fc_mac_acc_load  : conv_mac_acc_load;
    assign mac_acc_load_data = fc_mac_select ? fc_mac_acc_in    : conv_mac_acc_load_data;
    assign mac_en            = fc_mac_select ? fc_mac_en        : conv_mac_en;
    assign mac_operand_a     = fc_mac_select ? fc_mac_operand_a : conv_mac_operand_a;
    assign mac_operand_b     = fc_mac_select ? fc_mac_operand_b : conv_mac_operand_b;

    mac_unit u_shared_mac (
        .clk           (clk),
        .rst_n         (rst_n),
        .acc_clear     (1'b0),
        .acc_load      (mac_acc_load),
        .acc_load_data (mac_acc_load_data),
        .mac_en        (mac_en),
        .operand_a     (mac_operand_a),
        .operand_b     (mac_operand_b),
        .acc_out       (mac_acc_out)
    );

    // ========================================================
    // Convolution Engine
    // ========================================================
    assign conv_pixel_data = pixel_buffer[conv_pixel_addr];

    convolution u_convolution (
        .clk               (clk),
        .rst_n             (rst_n),
        .start             (conv_start),
        .pixel_addr        (conv_pixel_addr),
        .pixel_data        (conv_pixel_data),
        .conv_w_addr       (conv_w_addr),
        .conv_w_data       (conv_w_data),
        .conv_b_addr       (conv_b_addr),
        .conv_b_data       (conv_b_data),
        .mac_en            (conv_mac_en),
        .mac_acc_load      (conv_mac_acc_load),
        .mac_acc_load_data (conv_mac_acc_load_data),
        .mac_operand_a     (conv_mac_operand_a),
        .mac_operand_b     (conv_mac_operand_b),
        .mac_acc_out       (mac_acc_out),
        .out_valid         (conv_out_valid),
        .out_ready         (conv_out_ready),
        .out_index         (conv_out_index),
        .out_data          (conv_out_data),
        .done              (conv_done)
    );

    // ========================================================
    // ReLU + Fixed-Point Requantization
    // ========================================================
    relu u_relu (
        .clk       (clk),
        .rst_n     (rst_n),
        .in_valid  (conv_out_valid),
        .in_ready  (conv_out_ready),
        .in_data   (conv_out_data),
        .in_index  (conv_out_index),
        .out_valid (relu_out_valid),
        .out_ready (relu_out_ready),
        .out_data  (relu_out_data),
        .out_index (relu_out_index)
    );

    // ========================================================
    // 2x2 Max Pooling
    // ========================================================
    max_pool u_max_pool (
        .clk       (clk),
        .rst_n     (rst_n),
        .in_valid  (relu_out_valid),
        .in_ready  (relu_out_ready),
        .in_data   (relu_out_data),
        .in_index  (relu_out_index),
        .out_valid (pool_out_valid),
        .out_ready (pool_out_ready),
        .out_data  (pool_out_data),
        .out_index (pool_out_index)
    );

    // ========================================================
    // Fully Connected (streaming directly to Argmax)
    // ========================================================
    fully_connected u_fully_connected (
        .clk           (clk),
        .rst_n         (rst_n),
        .start         (fc_start),
        .done          (fc_done),
        .in_valid      (pool_out_valid),
        .in_ready      (pool_out_ready),
        .in_data       (pool_out_data),
        .in_index      (pool_out_index),
        .score_valid   (fc_score_valid),
        .score_ready   (fc_score_ready),
        .score_data    (fc_score_data),
        .score_index   (fc_score_index),
        .fc_w_addr     (fc_w_addr),
        .fc_w_data     (fc_w_data),
        .fc_b_addr     (fc_b_addr),
        .fc_b_data     (fc_b_data),
        .mac_operand_a (fc_mac_operand_a),
        .mac_operand_b (fc_mac_operand_b),
        .mac_acc_load  (fc_mac_acc_load),
        .mac_en        (fc_mac_en),
        .mac_acc_in    (fc_mac_acc_in),
        .mac_acc_out   (mac_acc_out)
    );

    // ========================================================
    // Streaming Argmax
    // ========================================================
    argmax u_argmax (
        .clk         (clk),
        .rst_n       (rst_n),
        .start       (argmax_start),
        .score_valid (fc_score_valid),
        .score_ready (fc_score_ready),
        .score_data  (fc_score_data),
        .score_index (fc_score_index),
        .class_out   (class_out),
        .done        (argmax_done)
    );

    // ========================================================
    // Top-Level Outputs & Control
    // ========================================================
    assign done         = (state == STATE_DONE);
    assign conv_start   = (state == STATE_START_PIPELINE);
    assign fc_start     = (state == STATE_START_PIPELINE);
    assign argmax_start = (state == STATE_START_PIPELINE);

    always @(*) begin
        pixel_ready = 1'b0;
        if (state == STATE_LOAD_IMAGE &&
            pixel_count < 7'd64 &&
            pixel_index == pixel_count[5:0]) begin
            pixel_ready = 1'b1;
        end
    end

    // ========================================================
    // Top-Level Sequential FSM
    // ========================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= STATE_IDLE;
            pixel_count   <= 7'd0;
            fc_mac_select <= 1'b0;
        end else begin
            case (state)
                STATE_IDLE: begin
                    fc_mac_select <= 1'b0;
                    if (start) begin
                        pixel_count <= 7'd0;
                        state       <= STATE_LOAD_IMAGE;
                    end
                end

                STATE_LOAD_IMAGE: begin
                    if (pixel_valid && pixel_ready) begin
                        pixel_buffer[pixel_index] <= pixel_data;

                        if (pixel_count == 7'd63) begin
                            pixel_count <= 7'd64;
                            state       <= STATE_START_PIPELINE;
                        end else begin
                            pixel_count <= pixel_count + 7'd1;
                        end
                    end
                end

                STATE_START_PIPELINE: begin
                    fc_mac_select <= 1'b0;
                    state         <= STATE_RUN_CNN;
                end

                STATE_RUN_CNN: begin
                    if (conv_done)
                        fc_mac_select <= 1'b1;

                    if (fc_done && argmax_done)
                        state <= STATE_DONE;
                end

                STATE_DONE: begin
                    if (!start)
                        state <= STATE_IDLE;
                end

                default: begin
                    state         <= STATE_IDLE;
                    pixel_count   <= 7'd0;
                    fc_mac_select <= 1'b0;
                end
            endcase
        end
    end

endmodule
