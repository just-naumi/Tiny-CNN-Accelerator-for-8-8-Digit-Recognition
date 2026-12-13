
`timescale 1ns/1ps

// ============================================================
// Module : fully_connected
// Stage  : 3.5.1
//
// Purpose:
// 1. Receive 18 INT8 features from MaxPool.
// 2. Store features in an internal buffer.
// 3. Calculate 10 output class scores.
// 4. Reuse the shared MAC unit.
// 5. Store 10 INT32 scores for the Argmax stage.
//
// FC Architecture:
// Input  : 18 INT8 features
// Weights: 180 INT8 values
// Bias   : 10 INT32 values
// Output : 10 INT32 scores
//
// MAC workload:
// 10 classes x 18 features = 180 MACs
//
// Weight address:
// class_index * 18 + feature_index
//
// Bias address:
// class_index
// ============================================================

module fully_connected (

    // --------------------------------------------------------
    // 1. CLOCK AND RESET
    // --------------------------------------------------------

    input wire clk,
    input wire rst_n,

    // --------------------------------------------------------
    // 2. CONTROL INTERFACE
    // --------------------------------------------------------

    input wire start,
    output wire done,

    // --------------------------------------------------------
    // 3. FEATURE INPUT INTERFACE
    //
    // Receives 18 INT8 features from MaxPool.
    // Uses valid/ready handshake.
    // --------------------------------------------------------

    input wire in_valid,
    output wire in_ready,

    input wire signed [7:0] in_data,
    input wire [4:0] in_index,

    // --------------------------------------------------------
    // 4. SCORE OUTPUT INTERFACE
    //
    // Produces 10 INT32 scores for Argmax.
    // Uses valid/ready handshake.
    // --------------------------------------------------------

    output wire score_valid,
    input wire score_ready,

    output wire signed [31:0] score_data,
    output wire [3:0] score_index,

    // --------------------------------------------------------
    // 5. FC WEIGHT ROM INTERFACE
    // --------------------------------------------------------

    output wire [7:0] fc_w_addr,
    input wire signed [7:0] fc_w_data,

    output wire [3:0] fc_b_addr,
    input wire signed [31:0] fc_b_data,

    // --------------------------------------------------------
    // 6. SHARED MAC INTERFACE
    // --------------------------------------------------------

    output wire signed [7:0] mac_operand_a,
    output wire signed [7:0] mac_operand_b,

    output wire mac_acc_load,
    output wire mac_en,

    output wire signed [31:0] mac_acc_in,
    input wire signed [31:0] mac_acc_out

);

    // --------------------------------------------------------
    // 7. PARAMETERS
    // --------------------------------------------------------

    // Number of input features from MaxPool.
    localparam integer FEATURE_COUNT = 18;

    // Number of output classes.
    localparam integer CLASS_COUNT = 10;

    // Total number of FC weights.
    localparam integer WEIGHT_COUNT = FEATURE_COUNT * CLASS_COUNT;


    // --------------------------------------------------------
    // 8. FSM STATE DEFINITIONS
    // --------------------------------------------------------

    localparam [2:0] STATE_IDLE         = 3'd0;
    localparam [2:0] STATE_LOAD_FEATURES = 3'd1;
    localparam [2:0] STATE_BIAS_LOAD    = 3'd2;
    localparam [2:0] STATE_MAC_EXEC     = 3'd3;
    localparam [2:0] STATE_STORE_SCORE  = 3'd4;
    localparam [2:0] STATE_NEXT_CLASS   = 3'd5;
    localparam [2:0] STATE_OUTPUT       = 3'd6;
    localparam [2:0] STATE_DONE         = 3'd7;

    // Register storing the current FSM state.
    reg [2:0] state;


    // --------------------------------------------------------
    // 9. FEATURE BUFFER
    // --------------------------------------------------------

    // Stores 18 signed INT8 features from MaxPool.
    //
    // Feature ordering:
    // 0-8  : Channel 0
    // 9-17 : Channel 1

    reg signed [7:0] feature_buffer [0:17];


    // --------------------------------------------------------
    // 10. SCORE BUFFER
    // --------------------------------------------------------

    // Stores 10 signed INT32 class scores.
    //
    // score_buffer[0] = Class 0 score
    // score_buffer[1] = Class 1 score
    // ...
    // score_buffer[9] = Class 9 score

    reg signed [31:0] score_buffer [0:9];


    // --------------------------------------------------------
    // 11. INTERNAL COUNTERS
    // --------------------------------------------------------

    // Counts received input features: 0-18.
    reg [4:0] feature_count;

    // Current FC output class: 0-9.
    reg [3:0] class_index;

    // Current feature being processed by MAC: 0-17.
    reg [4:0] feature_index;

    // Current score being sent to the output.
    reg [3:0] score_count;

    // Experimental registered FC weight base address.
    reg [7:0] fc_base_addr;


    // --------------------------------------------------------
    // 12. INTERNAL CONTROL REGISTERS
    // --------------------------------------------------------

    assign fc_w_addr =
        fc_base_addr + {3'b000, feature_index};

    // Alamat bias sama dengan indeks kelas.
    assign fc_b_addr = class_index;

     // Operand A berasal dari feature buffer.
    assign mac_operand_a = feature_buffer[feature_index];

    // Operand B berasal dari FC weight ROM.
    assign mac_operand_b = fc_w_data;

    // Data bias dikirim ke input accumulator MAC.
    assign mac_acc_in = fc_b_data;


    // --------------------------------------------------------
    // 15. SCORE OUTPUT CONNECTION
    // --------------------------------------------------------

    // Score yang dikirim berasal dari score buffer.
    assign score_data = score_buffer[score_count];

    // Indeks score menunjukkan kelas 0 sampai 9.
    assign score_index = score_count;

    // --------------------------------------------------------
    // 16. FSM CONTROL OUTPUTS
    // --------------------------------------------------------

    // FC menerima fitur hanya ketika berada di LOAD_FEATURES.
    // Index harus sesuai dengan urutan fitur yang diharapkan.
    assign in_ready =
        (state == STATE_LOAD_FEATURES) &&
        (feature_count < 5'd18) &&
        (in_index == feature_count);

    // Score valid selama FC berada di STATE_OUTPUT.
    assign score_valid = (state == STATE_OUTPUT);

    // Done aktif ketika seluruh 10 score sudah dikirim.
    assign done = (state == STATE_DONE);

    // Muat bias tepat selama satu siklus BIAS_LOAD.
    assign mac_acc_load = (state == STATE_BIAS_LOAD);

    // Aktifkan MAC selama state MAC_EXEC.
    assign mac_en = (state == STATE_MAC_EXEC);


    // --------------------------------------------------------
    // 17. FSM SEQUENTIAL LOGIC
    // --------------------------------------------------------

    always @(posedge clk or negedge rst_n) begin

        // ----------------------------------------------------
        // ASYNCHRONOUS RESET
        // ----------------------------------------------------

        if (!rst_n) begin

            state <= STATE_IDLE;

            feature_count <= 5'd0;
            class_index   <= 4'd0;
            feature_index <= 5'd0;
            score_count   <= 4'd0;
            fc_base_addr  <= 8'd0;

        end else begin

            // ------------------------------------------------
            // FSM STATE EXECUTION
            // ------------------------------------------------

            case (state)

                // ============================================
                // STATE 0: IDLE
                // ============================================

                STATE_IDLE: begin

                    if (start) begin

                        feature_count <= 5'd0;
                        class_index   <= 4'd0;
                        feature_index <= 5'd0;
                        score_count   <= 4'd0;
                        fc_base_addr  <= 8'd0;

                        state <= STATE_LOAD_FEATURES;

                    end

                end


                // ============================================
                // STATE 1: LOAD_FEATURES
                // ============================================

                STATE_LOAD_FEATURES: begin

                    // Simpan fitur hanya ketika handshake terjadi.
                    if (in_valid && in_ready) begin

                        feature_buffer[feature_count] <= in_data;

                        if (feature_count == 5'd17) begin

                            feature_count <= feature_count + 1'b1;

                            class_index   <= 4'd0;
                            feature_index <= 5'd0;

                            state <= STATE_BIAS_LOAD;

                        end else begin

                            feature_count <= feature_count + 1'b1;

                        end

                    end

                end


                // ============================================
                // STATE 2: BIAS_LOAD
                // ============================================

                STATE_BIAS_LOAD: begin

                    // mac_acc_load aktif selama state ini.
                    // MAC mengambil bias dari fc_b_data.
                    //
                    // Setelah tepi clock, accumulator sudah
                    // berisi bias kelas saat ini.

                    feature_index <= 5'd0;

                    state <= STATE_MAC_EXEC;

                end


                // ============================================
                // STATE 3: MAC_EXEC
                // ============================================

                STATE_MAC_EXEC: begin

                    // Satu operasi MAC berlangsung setiap clock.
                    //
                    // Operand A = feature_buffer[feature_index]
                    // Operand B = fc_w_data
                    //
                    // Alamat bobot:
                    // class_index * 18 + feature_index

                    if (feature_index == 5'd17) begin

                        // MAC fitur ke-17 tetap dieksekusi
                        // pada tepi clock ini.
                        //
                        // Penyimpanan score dilakukan pada
                        // state berikutnya agar hasil MAC terakhir
                        // sudah masuk ke accumulator.

                        state <= STATE_STORE_SCORE;

                    end else begin

                        feature_index <= feature_index + 1'b1;

                    end

                end


                // ============================================
                // STATE 4: STORE_SCORE
                // ============================================

                STATE_STORE_SCORE: begin

                    // Simpan hasil akhir accumulator.
                    score_buffer[class_index] <= mac_acc_out;

                    state <= STATE_NEXT_CLASS;

                end


                // ============================================
                // STATE 5: NEXT_CLASS
                // ============================================

                STATE_NEXT_CLASS: begin

                    if (class_index == 4'd9) begin

                        // Seluruh kelas sudah selesai.
                        score_count <= 4'd0;

                        state <= STATE_OUTPUT;

                    end else begin

                        // Berpindah ke kelas berikutnya.
                        class_index <= class_index + 1'b1;

                        feature_index <= 5'd0;
                        fc_base_addr  <= fc_base_addr + 8'd18;

                        state <= STATE_BIAS_LOAD;

                    end

                end


                // ============================================
                // STATE 6: OUTPUT
                // ============================================

                STATE_OUTPUT: begin

                    // Score hanya berpindah ketika handshake.
                    if (score_valid && score_ready) begin

                        if (score_count == 4'd9) begin

                            state <= STATE_DONE;

                        end else begin

                            score_count <= score_count + 1'b1;

                        end

                    end

                end


                // ============================================
                // STATE 7: DONE
                // ============================================

                STATE_DONE: begin

                    // Satu frame selesai.
                    // Kembali ke IDLE untuk gambar berikutnya.

                    state <= STATE_IDLE;

                end


                // ============================================
                // DEFAULT STATE RECOVERY
                // ============================================

                default: begin

                    state <= STATE_IDLE;

                end

            endcase

        end

    end

endmodule
