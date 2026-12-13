`timescale 1ns/1ps  // Satuan waktu simulasi = 1 ns, presisi = 1 ps

// ============================================================
// Modul   : convolution
// Tahap   : 3.3
// Fungsi  : Mengendalikan Shared MAC dan Weight ROM untuk menghitung
//           Convolution 2D (input 8x8, 2 filter 3x3, stride 1, no padding).
//
// Catatan Arsitektur:
// - Modul ini TIDAK menginstansiasi mac_unit sendiri; ia hanya mengirim
//   sinyal kontrol & operand ke 1 Shared MAC di luar modul.
// - Menghasilkan 72 nilai raw accumulator INT32 (urutan: out_channel, out_y, out_x).
// ============================================================
module convolution (
    input  logic               clk,               // Clock sistem
    input  logic               rst_n,             // Reset aktif-low (0 = reset)
    input  logic               start,             // Pulsa 1 untuk memulai proses Conv

    // Antarmuka ke Input Buffer (64 piksel 8x8 INT8)
    output logic        [5:0]  pixel_addr,        // Alamat piksel = (out_y + ky)*8 + (out_x + kx)
    input  logic signed [7:0]  pixel_data,        // Data piksel signed INT8 dari buffer

    // Antarmuka ke Weight ROM (18 bobot Conv INT8 & 2 bias Conv INT32)
    output logic        [4:0]  conv_w_addr,       // Alamat bobot = out_channel*9 + ky*3 + kx
    input  logic signed [7:0]  conv_w_data,       // Data bobot signed INT8 dari ROM
    output logic        [1:0]  conv_b_addr,       // Alamat bias = out_channel (0 atau 1)
    input  logic signed [31:0] conv_b_data,       // Data bias signed INT32 dari ROM

    // Antarmuka ke Shared MAC Unit
    output logic               mac_en,            // Aktifkan 1 operasi MAC
    output logic               mac_acc_load,      // Muat bias ke accumulator MAC
    output logic signed [31:0] mac_acc_load_data, // Nilai bias yang dimuat ke MAC
    output logic signed [7:0]  mac_operand_a,     // Operand A = pixel_data
    output logic signed [7:0]  mac_operand_b,     // Operand B = conv_w_data
    input  logic signed [31:0] mac_acc_out,       // Hasil akumulasi INT32 dari MAC

    // Antarmuka Output (Handshake valid/ready ke tahap ReLU)
    output logic               out_valid,         // 1 jika out_data siap dibaca
    input  logic               out_ready,         // 1 jika penerima (ReLU) siap menerima
    output logic        [6:0]  out_index,         // Indeks output 0..71
    output logic signed [31:0] out_data,          // Raw Conv accumulator INT32
    output logic               done               // 1 jika seluruh 72 output Conv selesai
);

    // ========================================================
    // 1. DEFINISI STATE FSM CONVOLUTION
    // ========================================================

    // Encoding FSM menggunakan 3-bit.
    // Dipertahankan sama dengan encoding sebelumnya.

    localparam [2:0] IDLE       = 3'd0;
    localparam [2:0] BIAS_LOAD  = 3'd1;
    localparam [2:0] MAC_EXEC   = 3'd2;
    localparam [2:0] OUTPUT     = 3'd3;
    localparam [2:0] NEXT_PIXEL = 3'd4;
    localparam [2:0] DONE       = 3'd5;

    // Register state FSM.
    reg [2:0] state;
    reg [2:0] next_state;

    // ========================================================
    // 2. COUNTER KOORDINAT OUTPUT & KERNEL
    // ========================================================
    logic       out_channel;  // Filter aktif: 0 atau 1
    logic [2:0] out_y;        // Baris output: 0..5
    logic [2:0] out_x;        // Kolom output: 0..5
    logic [1:0] ky;           // Baris kernel 3x3: 0..2
    logic [1:0] kx;           // Kolom kernel 3x3: 0..2

    // Explicit 3-bit row/column sums. Reachable coordinates satisfy:
    // out_x/out_y = 0..5 and kx/ky = 0..2, so each sum is 0..7.
    logic [2:0] pixel_row_sum;
    logic [2:0] pixel_col_sum;

    // ========================================================
    // 3. PERHITUNGAN ALAMAT & SINYAL KONTROL KOMBINASIONAL
    // ========================================================
    always_comb begin
        // Alamat piksel = {row, column}. Each sum is deliberately
        // constrained to 3 bits because the FSM only visits 0..7.
        // This avoids a wider add between the shifted row and column sums.
        pixel_row_sum = out_y + {1'b0, ky};
        pixel_col_sum = out_x + {1'b0, kx};
        pixel_addr    = {pixel_row_sum, pixel_col_sum};

        // Alamat bobot: out_channel * 9 + ky * 3 + kx
        conv_w_addr = (out_channel ? 5'd9 : 5'd0) + ({3'd0, ky} * 5'd3) + {3'd0, kx};

        // Alamat bias: 0 untuk filter 0, 1 untuk filter 1
        conv_b_addr = {1'b0, out_channel};

        // Indeks output: out_channel * 36 + out_y * 6 + out_x (rentang 0..71)
        out_index   = (out_channel ? 7'd36 : 7'd0) + ({4'd0, out_y} * 7'd6) + {4'd0, out_x};

        // Sinyal kontrol default
        mac_acc_load      = 1'b0;
        mac_acc_load_data = conv_b_data;
        mac_en            = 1'b0;
        mac_operand_a     = pixel_data;
        mac_operand_b     = conv_w_data;
        out_valid         = 1'b0;
        out_data          = mac_acc_out;
        done              = 1'b0;
        next_state        = state;

        case (state)
            IDLE: begin
                if (start) begin
                    next_state = BIAS_LOAD;
                end
            end

            BIAS_LOAD: begin
                // Muat bias filter ke accumulator MAC pada tepi naik clock berikutnya
                mac_acc_load = 1'b1;
                next_state   = MAC_EXEC;
            end

            MAC_EXEC: begin
                // Jalankan 1 operasi MAC (pixel * weight + acc)
                mac_en = 1'b1;
                if (ky == 2'd2 && kx == 2'd2) begin
                    next_state = OUTPUT;  // Setelah MAC ke-9, hasil siap dikeluarkan
                end
            end

            OUTPUT: begin
                out_valid = 1'b1;
                if (out_ready) begin
                    next_state = NEXT_PIXEL;
                end
            end

            NEXT_PIXEL: begin
                if (out_channel == 1'b1 && out_y == 3'd5 && out_x == 3'd5) begin
                    next_state = DONE;       // Semua 72 posisi selesai
                end else begin
                    next_state = BIAS_LOAD;  // Lanjut ke posisi output berikutnya
                end
            end

            DONE: begin
                done       = 1'b1;
                next_state = IDLE;
            end

            default: next_state = IDLE;
        endcase
    end

    // ========================================================
    // 4. LOGIKA SEKUENSIAL FSM & COUNTER
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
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
                    // Pastikan indeks kernel mulai dari (0,0) sebelum masuk MAC_EXEC
                    ky <= 2'd0;
                    kx <= 2'd0;
                end

                MAC_EXEC: begin
                    // Majukan indeks kernel 3x3: kx (0..2), lalu ky (0..2)
                    if (kx == 2'd2) begin
                        kx <= 2'd0;
                        if (ky == 2'd2) begin
                            ky <= 2'd0;
                        end else begin
                            ky <= ky + 2'd1;
                        end
                    end else begin
                        kx <= kx + 2'd1;
                    end
                end

                NEXT_PIXEL: begin
                    // Majukan koordinat output: out_x (0..5) -> out_y (0..5) -> out_channel (0..1)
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

                default: ;
            endcase
        end
    end

endmodule
