"""Tahap 2C.6: Mengekspor bobot INT8 dan bias INT32 dari .npy menjadi file hexadecimal .mem untuk RTL.

Keempat file .mem yang dihasilkan nantinya dimuat oleh weight_rom.sv menggunakan $readmemh.
Setiap angka negatif dikonversi ke format two's complement (contoh: -1 INT8 -> FF, -1 INT32 -> FFFFFFFF),
lalu diverifikasi ulang dengan cara membaca balik file .mem (round-trip validation).
"""

import json  # Mengimpor json untuk menulis laporan ekspor weight_export_report.json
from pathlib import Path  # Mengimpor Path untuk mengelola alamat file & folder lintas OS

import numpy as np  # Mengimpor NumPy untuk membaca file .npy dan memvalidasi bentuk/isi array

# ============================================================
# 1. KONFIGURASI PATH
# ============================================================
BASE_DIR = Path(__file__).resolve().parent
QUANT_DIR = BASE_DIR / "golden_artifacts" / "quantized"
REPORT_PATH = QUANT_DIR / "weight_export_report.json"  # File laporan JSON hasil ekspor

# ============================================================
# 2. SPESIFIKASI EKSPOR MEMORI (.npy -> .mem)
# ============================================================
# Setiap kamus di dalam list ini mendefinisikan 1 file memori yang akan dibuat:
# - input           : nama file .npy sumber dari Tahap 2C.3
# - output          : nama file .mem tujuan untuk $readmemh di SystemVerilog
# - shape           : ukuran tensor yang wajib cocok
# - dtype           : tipe data wajib di NumPy
# - bits            : lebar bit per baris memori (8 untuk INT8, 32 untuk INT32)
# - mapping         : urutan pengalamatan di memori (wajib C-order agar sama dengan Golden Model)
# - address_formula : rumus alamat memori yang akan dipakai di RTL
EXPORT_SPECS = [
    {
        "input": "conv_weights_int8.npy",
        "output": "conv_weights_int8.mem",
        "shape": (2, 1, 3, 3),  # 2 filter x 1 channel x 3x3 = 18 bobot
        "dtype": np.dtype(np.int8),
        "bits": 8,
        "mapping": "C-order: output_channel, input_channel, kernel_y, kernel_x",
        "address_formula": "oc*9 + ky*3 + kx",
    },
    {
        "input": "conv_bias_int32.npy",
        "output": "conv_bias_int32.mem",
        "shape": (2,),  # 2 bias untuk filter 0 dan filter 1
        "dtype": np.dtype(np.int32),
        "bits": 32,
        "mapping": "C-order: output_channel",
        "address_formula": "oc",
    },
    {
        "input": "fc_weights_int8.npy",
        "output": "fc_weights_int8.mem",
        "shape": (10, 18),  # 10 kelas x 18 fitur = 180 bobot
        "dtype": np.dtype(np.int8),
        "bits": 8,
        "mapping": "C-order: class, feature",
        "address_formula": "class*18 + feature",
    },
    {
        "input": "fc_bias_int32.npy",
        "output": "fc_bias_int32.mem",
        "shape": (10,),  # 10 bias untuk kelas 0..9
        "dtype": np.dtype(np.int32),
        "bits": 32,
        "mapping": "C-order: class",
        "address_formula": "class",
    },
]


# ============================================================
# 3. KONVERSI SIGNED INTEGER <-> TWO'S COMPLEMENT HEX
# ============================================================
def signed_to_hex(value: int, bits: int) -> str:  # Mengubah integer bertanda jadi string HEX two's complement
    """Mengonversi integer bertanda (signed) menjadi string HEX two's complement berlebar tetap.

    Contoh 8-bit : signed_to_hex(-1, 8)  -> "FF",  signed_to_hex(10, 8)  -> "0A"
    Contoh 32-bit: signed_to_hex(-1, 32) -> "FFFFFFFF", signed_to_hex(1, 32) -> "00000001"
    """
    min_val = -(1 << (bits - 1))  # Batas bawah, misal 8-bit = -128
    max_val = (1 << (bits - 1)) - 1  # Batas atas, misal 8-bit = +127
    if value < min_val or value > max_val:  # Pastikan nilai tidak keluar rentang bit
        raise ValueError(f"Value {value} out of signed {bits}-bit range [{min_val}, {max_val}]")

    mask = (1 << bits) - 1  # Bitmask semua 1 sepanjang 'bits', misal 8-bit = 0xFF, 32-bit = 0xFFFFFFFF
    twos_comp = value & mask  # Operasi AND dengan mask otomatis menghasilkan two's complement untuk angka negatif
    hex_digits = bits // 4  # Setiap 1 digit HEX mewakili 4 bit (8-bit -> 2 digit, 32-bit -> 8 digit)
    return f"{twos_comp:0{hex_digits}X}"  # Format jadi huruf kapital & tambah angka 0 di depan jika kurang


def hex_to_signed(hex_str: str, bits: int) -> int:  # Mengembalikan string HEX two's complement jadi integer bertanda
    """Mengonversi string HEX two's complement kembali menjadi signed integer untuk verifikasi.

    Contoh: hex_to_signed("FF", 8) -> 255 - 256 = -1.
    """
    raw = int(hex_str, 16)  # Baca string HEX (basis 16) sebagai bilangan positif, misal "FF" -> 255
    sign_bit = 1 << (bits - 1)  # Nilai bit tanda paling kiri (MSB), misal 8-bit = 128 (0x80)
    if raw >= sign_bit:  # Jika bit paling kiri bernilai 1, berarti angka tersebut negatif
        raw -= 1 << bits  # Kurangi dengan 2^bits, contoh: 255 - 256 = -1
    return raw  # Kembalikan nilai signed integer


# ============================================================
# 4. EKSPOR DAN VALIDASI ROUND-TRIP
# ============================================================
def export_one(spec: dict) -> dict:  # Mengekspor 1 file .npy ke .mem dan memvalidasinya kembali
    """Membaca 1 array .npy, menulis file .mem, lalu menguji baca ulang (round-trip) agar 100% cocok."""
    in_path = QUANT_DIR / spec["input"]  # Path file .npy sumber
    out_path = QUANT_DIR / spec["output"]  # Path file .mem tujuan

    if not in_path.exists():  # Pastikan file .npy sudah ada dari Tahap 2C.3
        raise FileNotFoundError(f"Missing input array: {in_path}")

    array = np.load(in_path, allow_pickle=False)  # Muat array NumPy dengan aman
    if array.shape != spec["shape"]:  # Pastikan dimensi sesuai (misal (2, 1, 3, 3) atau (10, 18))
        raise ValueError(f"{in_path.name}: expected shape {spec['shape']}, got {array.shape}")
    if array.dtype != spec["dtype"]:  # Pastikan tipe data sesuai (int8 atau int32)
        raise TypeError(f"{in_path.name}: expected dtype {spec['dtype']}, got {array.dtype}")

    # Ratakan array dengan C-order (baris demi baris):
    # - Conv: addr = oc*9 + ky*3 + kx
    # - FC  : addr = class*18 + feature
    flat = array.reshape(-1, order="C")
    bits = spec["bits"]  # 8 atau 32 bit
    hex_digits = bits // 4  # 2 atau 8 digit HEX

    # Ubah setiap angka integer menjadi baris HEX two's complement
    hex_lines = [signed_to_hex(int(v), bits) for v in flat]
    # Tulis ke file .mem dengan akhiran newline standar (\n)
    out_path.write_text("\n".join(hex_lines) + "\n", encoding="utf-8")

    # --- Validasi Round-Trip: baca balik file .mem yang baru saja ditulis ---
    read_lines = [line.strip() for line in out_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    if len(read_lines) != flat.size:  # Jumlah baris di .mem wajib sama dengan jumlah parameter
        raise AssertionError(f"{out_path.name}: expected {flat.size} lines, got {len(read_lines)}")
    for idx, line in enumerate(read_lines):  # Periksa panjang digit setiap baris
        if len(line) != hex_digits:
            raise AssertionError(
                f"{out_path.name} line {idx}: expected {hex_digits} hex chars, got '{line}'"
            )

    # Konversi kembali setiap baris HEX menjadi integer lalu bandingkan dengan array asli
    decoded = np.array([hex_to_signed(line, bits) for line in read_lines], dtype=spec["dtype"])
    if not np.array_equal(decoded, flat):  # Jika ada 1 angka saja berbeda, hentikan dengan error
        raise AssertionError(f"{out_path.name}: round-trip mismatch against {in_path.name}")

    return {  # Kembalikan ringkasan hasil ekspor untuk dicetak & disimpan ke JSON
        "input_file": in_path.name,
        "output_file": out_path.name,
        "shape": list(spec["shape"]),
        "word_count": int(flat.size),
        "bit_width": bits,
        "hex_digits": hex_digits,
        "mapping": spec["mapping"],
        "address_formula": spec["address_formula"],
        "min_decimal": int(np.min(flat)),
        "max_decimal": int(np.max(flat)),
        "sample_first_4_hex": read_lines[:4],
        "round_trip_pass": True,
    }


def main():  # Fungsi utama Tahap 2C.6
    """Mengekspor keempat file .mem (total 210 parameter) dan menyimpan weight_export_report.json."""
    QUANT_DIR.mkdir(parents=True, exist_ok=True)  # Pastikan folder output ada

    results = []  # List penampung ringkasan keempat file
    total_words = 0  # Penghitung total parameter (harus 18 + 2 + 180 + 10 = 210)

    print("=" * 72)
    print("Stage 2C.6 — Weight Export (.npy -> .mem)")
    print("=" * 72)

    for spec in EXPORT_SPECS:  # Proses keempat file secara berurutan
        info = export_one(spec)
        results.append(info)
        total_words += info["word_count"]
        print(
            f"{info['output_file']:22s} | words={info['word_count']:3d} | "
            f"{info['bit_width']:2d}-bit ({info['hex_digits']} hex) | "
            f"range=[{info['min_decimal']}, {info['max_decimal']}] | round_trip=PASS"
        )

    if total_words != 210:  # Pastikan seluruh 210 parameter model terekspor
        raise RuntimeError(f"Expected 210 exported words total, got {total_words}")

    # Susun laporan JSON lengkap untuk dokumentasi dan referensi RTL
    report = {
        "stage": "2C.6",
        "description": "Export quantized INT8 weights and INT32 biases to SystemVerilog .mem files",
        "format": "two's complement uppercase hexadecimal for $readmemh",
        "total_parameters_exported": total_words,
        "all_round_trip_passed": True,
        "files": results,
    }
    REPORT_PATH.write_text(json.dumps(report, indent=2), encoding="utf-8")  # Simpan laporan JSON

    print("-" * 72)
    print(f"Total words exported : {total_words}/210")
    print(f"Export report JSON   : {REPORT_PATH}")
    print("Weight Export PASS: all .mem files ready for weight_rom.sv ($readmemh).")


if __name__ == "__main__":  # Jalankan main() hanya jika script dieksekusi langsung
    main()
