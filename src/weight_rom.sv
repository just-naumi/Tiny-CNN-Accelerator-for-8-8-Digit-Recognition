`timescale 1ns/1ps  // Satuan waktu simulasi = 1 nanodetik, ketelitian = 1 pikodetik

// ============================================================
// Modul   : weight_rom
// Tahap   : 3.1
// Fungsi  : Menyimpan dan menyediakan seluruh bobot (INT8) & bias (INT32) CNN.
//
// Kapasitas memori:
// - Conv weights : 18 x signed INT8  (alamat 0..17)
// - Conv biases  : 2  x signed INT32 (alamat 0..1)
// - FC weights   : 180 x signed INT8 (alamat 0..179)
// - FC biases    : 10 x signed INT32 (alamat 0..9)
//
// Perilaku baca (Asynchronous / Kombinasional):
// - Begitu alamat berubah, data output langsung ikut berubah tanpa menunggu clock.
// - Jika alamat di luar batas valid, output dikembalikan 0 agar aman.
// ============================================================
module weight_rom #(
    // Parameter jalur file .mem relatif terhadap folder root repository
    parameter CONV_WEIGHT_FILE = "model/artifacts/quantized/conv_weights_int8.mem",
    parameter CONV_BIAS_FILE   = "model/artifacts/quantized/conv_bias_int32.mem",
    parameter FC_WEIGHT_FILE   = "model/artifacts/quantized/fc_weights_int8.mem",
    parameter FC_BIAS_FILE     = "model/artifacts/quantized/fc_bias_int32.mem"
) (
    // --------------------------------------------------------
    // Antarmuka Bobot Convolution (alamat valid: 0..17)
    // Contoh: filter 1 posisi (0,0) -> addr = 1*9 + 0*3 + 0 = 9
    // --------------------------------------------------------
    input  logic        [4:0] conv_w_addr,  // 5-bit cukup untuk alamat 0..31 (terpakai 0..17)
    output logic signed [7:0] conv_w_data,  // Keluaran 1 bobot Conv bertipe signed INT8 (-127..127)

    // --------------------------------------------------------
    // Antarmuka Bias Convolution (alamat valid: 0..1)
    // --------------------------------------------------------
    input  logic        [1:0] conv_b_addr,  // 2-bit untuk memilih filter 0 atau filter 1
    output logic signed [31:0] conv_b_data, // Keluaran 1 bias Conv bertipe signed INT32 (misal -6097)

    // --------------------------------------------------------
    // Antarmuka Bobot Fully Connected (alamat valid: 0..179)
    // Contoh: kelas 3 fitur 5 -> addr = 3*18 + 5 = 59
    // --------------------------------------------------------
    input  logic        [7:0] fc_w_addr,    // 8-bit cukup untuk alamat 0..255 (terpakai 0..179)
    output logic signed [7:0] fc_w_data,    // Keluaran 1 bobot FC bertipe signed INT8

    // --------------------------------------------------------
    // Antarmuka Bias Fully Connected (alamat valid: 0..9)
    // --------------------------------------------------------
    input  logic        [3:0] fc_b_addr,    // 4-bit cukup untuk alamat 0..15 (terpakai 0..9)
    output logic signed [31:0] fc_b_data    // Keluaran 1 bias FC bertipe signed INT32
);

    // ========================================================
    // 1. DEKLARASI EMPAT BANK MEMORI (ARRAY)
    // ========================================================
    logic signed [7:0]  conv_w_mem [0:17];   // 18 sel memori, masing-masing 8-bit signed (INT8)
    logic signed [31:0] conv_b_mem [0:1];    // 2 sel memori, masing-masing 32-bit signed (INT32)
    logic signed [7:0]  fc_w_mem   [0:179];  // 180 sel memori, masing-masing 8-bit signed (INT8)
    logic signed [31:0] fc_b_mem   [0:9];    // 10 sel memori, masing-masing 32-bit signed (INT32)

    // ========================================================
    // 2. PEMUATAN ISI MEMORI DARI FILE .mem SAAT AWAL SIMULASI
    // ========================================================
    // Blok 'initial' berjalan sekali di t=0 untuk mengisi array dari file HEX two's complement
    // Contoh: baris "FF" di .mem akan dimuat menjadi -1 (karena array bertipe signed)
    initial begin
        $readmemh(CONV_WEIGHT_FILE, conv_w_mem);  // Muat 18 bobot Conv ke conv_w_mem[0..17]
        $readmemh(CONV_BIAS_FILE,   conv_b_mem);  // Muat 2 bias Conv ke conv_b_mem[0..1]
        $readmemh(FC_WEIGHT_FILE,   fc_w_mem);    // Muat 180 bobot FC ke fc_w_mem[0..179]
        $readmemh(FC_BIAS_FILE,     fc_b_mem);    // Muat 10 bias FC ke fc_b_mem[0..9]
    end

    // ========================================================
    // 3. PEMBACAAN MEMORI ASINKRON (KOMBINASIONAL)
    // ========================================================
    // always_comb otomatis mengevaluasi ulang setiap kali sinyal alamat input berubah
    always_comb begin
        // Nilai default = 0; jika alamat di luar rentang (misal conv_w_addr=18), output aman = 0
        conv_w_data = '0;
        conv_b_data = '0;
        fc_w_data   = '0;
        fc_b_data   = '0;

        // Baca bobot Conv jika alamat valid (0..17)
        if (conv_w_addr < 5'd18) begin
            conv_w_data = conv_w_mem[conv_w_addr];
        end

        // Baca bias Conv jika alamat valid (0..1)
        if (conv_b_addr < 2'd2) begin
            conv_b_data = conv_b_mem[conv_b_addr[0]];
        end

        // Baca bobot FC jika alamat valid (0..179)
        if (fc_w_addr < 8'd180) begin
            fc_w_data = fc_w_mem[fc_w_addr];
        end

        // Baca bias FC jika alamat valid (0..9)
        if (fc_b_addr < 4'd10) begin
            fc_b_data = fc_b_mem[fc_b_addr];
        end
    end

endmodule
