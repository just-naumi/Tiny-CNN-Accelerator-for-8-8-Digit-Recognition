`timescale 1ns/1ps  // Satuan waktu simulasi = 1 ns, presisi = 1 ps

// ============================================================
// Modul   : mac_unit
// Tahap   : 3.2
// Fungsi  : Unit Multiply-Accumulate (MAC) signed INT8 -> INT32.
//
// Operasi :
//   accumulator_next = accumulator + (operand_a * operand_b)
//
// Format data:
// - operand_a : signed INT8  (-128..127)
// - operand_b : signed INT8  (-128..127)
// - product   : signed INT16 (-16256..16384)
// - acc_out   : signed INT32
//
// Prioritas kontrol pada tepi naik clock:
// 1. Active-low reset (!rst_n) -> 0
// 2. acc_clear                 -> 0
// 3. acc_load                  -> acc_load_data (bias)
// 4. mac_en                    -> acc_out + (A * B)
// 5. Tidak ada kontrol aktif   -> tahan nilai sebelumnya
// ============================================================
module mac_unit (
    // --------------------------------------------------------
    // 1. CLOCK DAN RESET
    // --------------------------------------------------------
    input  logic               clk,           // Clock sistem
    input  logic               rst_n,         // Reset aktif-low (0 = reset)

    // --------------------------------------------------------
    // 2. KONTROL ACCUMULATOR
    // --------------------------------------------------------
    input  logic               acc_clear,     // Mengosongkan accumulator menjadi 0
    input  logic               acc_load,      // Memuat nilai awal (bias) ke accumulator
    input  logic signed [31:0] acc_load_data, // Data bias INT32 dari weight_rom

    // --------------------------------------------------------
    // 3. KONTROL MULTIPLY-ACCUMULATE
    // --------------------------------------------------------
    input  logic               mac_en,        // Mengaktifkan 1 operasi MAC pada tepi naik clock
    input  logic signed [7:0]  operand_a,     // Operand A: piksel / aktivasi signed INT8
    input  logic signed [7:0]  operand_b,     // Operand B: bobot signed INT8

    // --------------------------------------------------------
    // 4. OUTPUT ACCUMULATOR
    // --------------------------------------------------------
    output logic signed [31:0] acc_out        // Hasil akumulasi signed INT32
);

    // ========================================================
    // 5. SINYAL ARITMETIKA INTERNAL
    // ========================================================
    logic signed [15:0] operand_a_ext;  // Operand A diperlebar (sign-extend) ke 16-bit
    logic signed [15:0] operand_b_ext;  // Operand B diperlebar (sign-extend) ke 16-bit
    logic signed [15:0] product_int16;  // Hasil kali A * B dalam format signed INT16
    logic signed [31:0] product_int32;  // Hasil kali diperlebar ke signed INT32
    logic signed [31:0] acc_next;       // Nilai accumulator berikutnya (kombinasional)

    // ========================================================
    // 6. PERKALIAN & PENJUMLAHAN KOMBINASIONAL
    // ========================================================
    always_comb begin
        // Sign-extend 8-bit -> 16-bit: menyalin bit tanda (bit 7) sebanyak 8 kali
        // Contoh: -5 (8'b1111_1011) -> 16'b1111_1111_1111_1011 (-5)
        operand_a_ext = { {8{operand_a[7]}}, operand_a };
        operand_b_ext = { {8{operand_b[7]}}, operand_b };

        // Perkalian signed 16-bit: -128*127 = -16256, -128*-128 = 16384 (muat di INT16)
        product_int16 = operand_a_ext * operand_b_ext;

        // Sign-extend hasil kali 16-bit -> 32-bit sebelum dijumlahkan ke accumulator
        product_int32 = { {16{product_int16[15]}}, product_int16 };

        // Hitung calon nilai accumulator berikutnya
        acc_next = acc_out + product_int32;
    end

    // ========================================================
    // 7. REGISTER ACCUMULATOR SEKUENSIAL
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin                 // Prioritas 1: reset aktif-low
            acc_out <= 32'sd0;
        end else if (acc_clear) begin     // Prioritas 2: clear accumulator
            acc_out <= 32'sd0;
        end else if (acc_load) begin      // Prioritas 3: muat bias INT32
            acc_out <= acc_load_data;
        end else if (mac_en) begin        // Prioritas 4: simpan hasil MAC baru
            acc_out <= acc_next;
        end
        // Prioritas 5: jika semua kontrol 0, acc_out otomatis menahan nilai sebelumnya
    end

endmodule
