`timescale 1ns/1ps

// ============================================================
// Module : convolution
// Lang   : Pure Verilog-2001 (Synthesizable)
// Purpose: Controls the shared MAC and weight ROM to compute
//          2D Convolution (8x8 input, 2x 3x3 filters, stride 1,
//          valid padding -> 2x6x6 = 72 INT32 outputs).
// Area   : Shift-add address generation (zero multipliers);
//          no internal buffer or local MAC instance.
// ============================================================
module convolution (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,

    // Input image buffer interface (64 x INT8)
    output wire        [5:0]  pixel_addr,
    input  wire signed [7:0]  pixel_data,

    // Weight ROM interface (18 x INT8 weights, 2 x INT32 biases)
    output wire        [4:0]  conv_w_addr,
    input  wire signed [7:0]  conv_w_data,
    output wire               conv_b_addr,
    input  wire signed [31:0] conv_b_data,

    // Shared MAC interface
    output reg                mac_en,
    output reg                mac_acc_load,
    output wire signed [31:0] mac_acc_load_data,
    output wire signed [7:0]  mac_operand_a,
    output wire signed [7:0]  mac_operand_b,
    input  wire signed [31:0] mac_acc_out,

    // Valid/ready output stream to ReLU (72 x INT32)
    output reg                out_valid,
    input  wire               out_ready,
    output wire        [6:0]  out_index,
    output wire signed [31:0] out_data,
    output reg                done
);

    // FSM states (3-bit binary encoded for minimal flip-flops)
    localparam [2:0] IDLE       = 3'd0;
    localparam [2:0] BIAS_LOAD  = 3'd1;
    localparam [2:0] MAC_EXEC   = 3'd2;
    localparam [2:0] OUTPUT     = 3'd3;
    localparam [2:0] NEXT_PIXEL = 3'd4;
    localparam [2:0] DONE       = 3'd5;

    reg [2:0] state;
    reg [2:0] next_state;

    // Coordinate counters
    reg       out_channel; // 0..1
    reg [2:0] out_y;       // 0..5
    reg [2:0] out_x;       // 0..5
    reg [1:0] ky;          // 0..2
    reg [1:0] kx;          // 0..2

    // Shift-add address calculation (zero multipliers)
    wire [2:0] pixel_row_sum;
    wire [2:0] pixel_col_sum;
    wire [4:0] ky_x3;
    wire [6:0] out_y_x6;

    assign pixel_row_sum = out_y + {1'b0, ky};
    assign pixel_col_sum = out_x + {1'b0, kx};
    assign pixel_addr    = {pixel_row_sum, pixel_col_sum};

    assign ky_x3       = {2'b00, ky, 1'b0} + {3'b000, ky};
    assign conv_w_addr = (out_channel ? 5'd9 : 5'd0) + ky_x3 + {3'b000, kx};
    assign conv_b_addr = out_channel;

    assign out_y_x6  = {2'b00, out_y, 2'b00} + {3'b000, out_y, 1'b0};
    assign out_index = (out_channel ? 7'd36 : 7'd0) + out_y_x6 + {4'b0000, out_x};

    // Datapath pass-throughs to shared MAC and ReLU
    assign mac_acc_load_data = conv_b_data;
    assign mac_operand_a     = pixel_data;
    assign mac_operand_b     = conv_w_data;
    assign out_data          = mac_acc_out;

    // Combinational FSM next-state and control outputs
    always @(*) begin
        mac_acc_load = 1'b0;
        mac_en       = 1'b0;
        out_valid    = 1'b0;
        done         = 1'b0;
        next_state   = state;

        case (state)
            IDLE: begin
                if (start)
                    next_state = BIAS_LOAD;
            end

            BIAS_LOAD: begin
                mac_acc_load = 1'b1;
                next_state   = MAC_EXEC;
            end

            MAC_EXEC: begin
                mac_en = 1'b1;
                if (ky == 2'd2 && kx == 2'd2)
                    next_state = OUTPUT;
            end

            OUTPUT: begin
                out_valid = 1'b1;
                if (out_ready)
                    next_state = NEXT_PIXEL;
            end

            NEXT_PIXEL: begin
                if (out_channel == 1'b1 && out_y == 3'd5 && out_x == 3'd5)
                    next_state = DONE;
                else
                    next_state = BIAS_LOAD;
            end

            DONE: begin
                done       = 1'b1;
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end
        endcase
    end

    // Sequential FSM and counters
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= IDLE;
            out_channel <= 1'b0;
            out_y       <= 3'd0;
            out_x       <= 3'd0;
            ky          <= 2'd0;
            kx          <= 2'd0;
        end else begin
            state <= next_state;

            case (state)
                IDLE: begin
                    if (start) begin
                        out_channel <= 1'b0;
                        out_y       <= 3'd0;
                        out_x       <= 3'd0;
                        ky          <= 2'd0;
                        kx          <= 2'd0;
                    end
                end

                BIAS_LOAD: begin
                    ky <= 2'd0;
                    kx <= 2'd0;
                end

                MAC_EXEC: begin
                    if (kx == 2'd2) begin
                        kx <= 2'd0;
                        if (ky == 2'd2)
                            ky <= 2'd0;
                        else
                            ky <= ky + 2'd1;
                    end else begin
                        kx <= kx + 2'd1;
                    end
                end

                NEXT_PIXEL: begin
                    if (out_x == 3'd5) begin
                        out_x <= 3'd0;
                        if (out_y == 3'd5) begin
                            out_y       <= 3'd0;
                            out_channel <= ~out_channel;
                        end else begin
                            out_y <= out_y + 3'd1;
                        end
                    end else begin
                        out_x <= out_x + 3'd1;
                    end
                end

                default: begin
                    // Hold counters in OUTPUT/DONE
                end
            endcase
        end
    end

endmodule
