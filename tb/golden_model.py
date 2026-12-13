"""Tahap 2C.4: Model referensi (Golden Model) Tiny CNN yang murni memakai aritmetika integer.

Program ini sengaja TIDAK mengimpor PyTorch dan TIDAK memakai operasi float saat inference.
Script membaca array INT8/INT32 & metadata skala dari Tahap 2C.3, lalu menghasilkan
kelas prediksi serta test vector INT8 untuk verifikasi testbench SystemVerilog nanti.

Tata letak tensor mengikuti konvensi PyTorch NCHW / Linear:
- Bobot Conv     : [out_channel, in_channel, kernel_y, kernel_x]
- Aktivasi Conv  : [channel, y, x]
- Indeks Flatten : channel * 9 + y * 3 + x
- Bobot FC       : [class, feature]
"""

import argparse  # Mengimpor argparse agar script bisa menerima opsi command-line seperti --self-test
import csv  # Mengimpor csv untuk menulis file tabel prediksi dan test vector
import json  # Mengimpor json untuk membaca quantization_params.json & menulis integer_golden_report.json
from pathlib import Path  # Mengimpor Path untuk mengelola alamat file/folder lintas OS
from typing import Any  # Tipe petunjuk (type hint) untuk nilai kamus yang fleksibel

import numpy as np  # Mengimpor NumPy untuk array integer (int8, int32) dan pemuatan file .npy
from sklearn.datasets import load_digits  # Memuat dataset angka 8x8 asli (nilai piksel 0..16)
from sklearn.model_selection import train_test_split  # Mengambil 360 gambar test yang sama seperti training

BASE_DIR = Path(__file__).resolve().parent
ARTIFACT_DIR = BASE_DIR.parent / "model" / "artifacts"
QUANT_DIR = ARTIFACT_DIR / "quantized"  # Folder model/artifacts/quantized/

PARAMS_PATH = QUANT_DIR / "quantization_params.json"  # File skala, multiplier, shift dari Tahap 2C.3
CONV_WEIGHTS_PATH = QUANT_DIR / "conv_weights_int8.npy"  # File 18 bobot Conv INT8
CONV_BIAS_PATH = QUANT_DIR / "conv_bias_int32.npy"  # File 2 bias Conv INT32
FC_WEIGHTS_PATH = QUANT_DIR / "fc_weights_int8.npy"  # File 180 bobot FC INT8
FC_BIAS_PATH = QUANT_DIR / "fc_bias_int32.npy"  # File 10 bias FC INT32

OUTPUT_PREDICTIONS = QUANT_DIR / "integer_golden_predictions.csv"  # Output prediksi + 10 skor INT32
OUTPUT_VECTORS = QUANT_DIR / "integer_golden_vectors.csv"  # Output 64 piksel INT8 + kelas harapan untuk RTL
OUTPUT_REPORT = QUANT_DIR / "integer_golden_report.json"  # Output laporan ringkas Tahap 2C.4

SEED = 42  # Kunci acak tetap agar 360 gambar test sama persis dengan Tahap 2B
TEST_SIZE = 0.20  # Proporsi data uji 20% = 360 gambar
INT8_MIN, INT8_MAX = -128, 127  # Batas bilangan signed 8-bit
INT32_MIN, INT32_MAX = -(2**31), 2**31 - 1  # Batas bilangan signed 32-bit (-2.147.483.648 .. +2.147.483.647)
INT64_MIN, INT64_MAX = -(2**63), 2**63 - 1  # Batas bilangan signed 64-bit untuk produk requantization


def round_divide_ties_to_even(numerator: int, denominator: int) -> int:  # Pembagian integer dengan pembulatan ke genap
    """Membulatkan pecahan integer (numerator / denominator) ke terdekat; tepat .5 dibulatkan ke genap.

    Mendukung pembilang positif maupun negatif tanpa memakai floating-point sama sekali,
    sehingga perilakunya bisa ditiru persis oleh hardware RTL.
    Contoh: round_divide_ties_to_even(5, 2) -> 2.5 dibulatkan ke genap terdekat = 2.
    Contoh: round_divide_ties_to_even(3, 2) -> 1.5 dibulatkan ke genap terdekat = 2.
    """
    if denominator <= 0:  # Penyebut wajib positif agar tidak error bagi nol atau tanda terbalik
        raise ValueError("denominator must be positive")

    sign = -1 if numerator < 0 else 1  # Simpan tanda positif/negatif dari pembilang
    # divmod membagi bilangan positif lalu mengembalikan (hasil_bagi, sisa_bagi)
    # Contoh: divmod(5, 2) -> quotient=2, remainder=1
    quotient, remainder = divmod(abs(int(numerator)), int(denominator))
    twice_remainder = 2 * remainder  # Kalikan sisa dengan 2 agar mudah dibandingkan dengan penyebut tanpa koma

    if twice_remainder > denominator:  # Jika sisa > 0.5 (misal 2*2 > 3), bulatkan ke atas
        quotient += 1
    elif twice_remainder == denominator and (quotient & 1):  # Jika tepat 0.5 dan quotient ganjil (bit terakhir 1), naikkan jadi genap
        quotient += 1

    return sign * quotient  # Kembalikan tanda asli dikali hasil pembulatan


def check_int32(value: int, context: str) -> int:  # Memastikan nilai tidak melebihi batas signed INT32
    """Memeriksa accumulator atau skor sebelum disimpan sebagai signed INT32."""
    value = int(value)  # Pastikan bertipe Python int
    if value < INT32_MIN or value > INT32_MAX:  # Jika keluar batas 32-bit, hentikan program (overflow!)
        raise OverflowError(f"{context}={value} is outside signed INT32.")
    return value  # Kembalikan nilai jika aman


def quantize_input_image(pixel_image: np.ndarray) -> np.ndarray:  # Mengubah piksel 0..16 menjadi INT8 0..127
    """Memetakan piksel asli Digits (0..16) ke signed INT8 (0..127) murni memakai integer.

    Saat training, input dinormalisasi pixel/16.0. Dengan skala input Sx=1/127:
        q = round((pixel/16) / (1/127)) = round(pixel * 127 / 16)
    Contoh: piksel=8 -> round(8 * 127 / 16) = round(63.5) = 64 (ties-to-even).
    """
    pixels = np.asarray(pixel_image)  # Ubah input menjadi array NumPy
    if pixels.shape != (8, 8):  # Wajib berukuran 8x8 piksel
        raise ValueError(f"Expected input image shape (8,8), got {pixels.shape}.")
    if not np.isfinite(pixels).all():  # Pastikan tidak ada NaN atau Inf
        raise ValueError("Input image contains NaN or Inf.")

    rounded_pixels = np.rint(pixels).astype(np.int64)  # Pastikan nilai piksel asli berupa bilangan bulat
    if not np.array_equal(pixels, rounded_pixels):  # Tolak jika ada piksel desimal
        raise ValueError("Digits source pixels must be integer-valued.")
    if np.any(rounded_pixels < 0) or np.any(rounded_pixels > 16):  # Piksel Digits harus di rentang [0, 16]
        raise ValueError("Digits pixels must be in the range [0,16].")

    quantized = np.empty((8, 8), dtype=np.int8)  # Siapkan array kosong 8x8 bertipe signed INT8
    for y in range(8):  # Loop baris 0..7
        for x in range(8):  # Loop kolom 0..7
            # Hitung round(pixel * 127 / 16) secara eksak tanpa float
            q = round_divide_ties_to_even(int(rounded_pixels[y, x]) * 127, 16)
            if q < 0 or q > 127:  # Pastikan hasil masuk rentang [0, 127]
                raise RuntimeError(f"Quantized input value {q} is outside [0,127].")
            quantized[y, x] = q  # Simpan nilai INT8 ke posisi (y, x)
    return quantized  # Kembalikan gambar 8x8 INT8


def load_integer_parameters() -> tuple[dict[str, Any], dict[str, np.ndarray]]:  # Memuat bobot .npy & parameter JSON
    """Memuat dan memvalidasi seluruh array integer serta metadata kuantisasi dari Tahap 2C.3."""
    if not PARAMS_PATH.exists():  # Pastikan quantization_params.json sudah ada
        raise FileNotFoundError(f"Quantization parameters not found: {PARAMS_PATH}")

    with PARAMS_PATH.open("r", encoding="utf-8") as handle:  # Baca isi JSON parameter
        params = json.load(handle)

    required_files = {  # Daftar 4 file array bobot/bias wajib
        "conv_weights": CONV_WEIGHTS_PATH,
        "conv_bias": CONV_BIAS_PATH,
        "fc_weights": FC_WEIGHTS_PATH,
        "fc_bias": FC_BIAS_PATH,
    }
    for name, path in required_files.items():  # Cek keberadaan keempat file .npy
        if not path.exists():
            raise FileNotFoundError(f"Missing {name} array: {path}")

    arrays = {  # Muat keempat file .npy ke memori
        "conv_weights": np.load(CONV_WEIGHTS_PATH, allow_pickle=False),
        "conv_bias": np.load(CONV_BIAS_PATH, allow_pickle=False),
        "fc_weights": np.load(FC_WEIGHTS_PATH, allow_pickle=False),
        "fc_bias": np.load(FC_BIAS_PATH, allow_pickle=False),
    }

    expected = {  # Ukuran & tipe data wajib untuk setiap array
        "conv_weights": ((2, 1, 3, 3), np.dtype(np.int8)),
        "conv_bias": ((2,), np.dtype(np.int32)),
        "fc_weights": ((10, 18), np.dtype(np.int8)),
        "fc_bias": ((10,), np.dtype(np.int32)),
    }

    total_parameters = 0  # Penghitung total parameter (harus 210)
    for name, (expected_shape, expected_dtype) in expected.items():  # Validasi shape, dtype, & jumlah parameter
        array = arrays[name]
        if array.shape != expected_shape:
            raise ValueError(
                f"{name}: expected shape {expected_shape}, got {array.shape}."
            )
        if array.dtype != expected_dtype:
            raise TypeError(
                f"{name}: expected dtype {expected_dtype}, got {array.dtype}."
            )
        if not np.isfinite(array).all():
            raise ValueError(f"{name} contains non-finite values.")
        total_parameters += int(array.size)  # Tambahkan jumlah elemen ke total

    if total_parameters != 210:  # Pastikan total parameter tepat 210
        raise RuntimeError(
            f"Expected exactly 210 integer parameters, got {total_parameters}."
        )

    # Pastikan bobot simetris berada di rentang [-127, 127] (tidak ada -128)
    if np.any(arrays["conv_weights"] < -127) or np.any(arrays["conv_weights"] > 127):
        raise ValueError("Conv weights are outside the declared [-127,127] range.")
    if np.any(arrays["fc_weights"] < -127) or np.any(arrays["fc_weights"] > 127):
        raise ValueError("FC weights are outside the declared [-127,127] range.")

    # Ambil parameter skala & requantization dari JSON lalu validasi nilainya
    input_scale = float(params["input_quantization"]["scale"])
    activation_scale = float(params["conv"]["activation_output_scale"])
    multiplier = int(params["conv"]["requantization"]["multiplier"])
    right_shift = int(params["conv"]["requantization"]["right_shift"])

    if not np.isclose(input_scale, 1.0 / 127.0, rtol=0.0, atol=1e-15):
        raise ValueError(f"Unexpected input scale {input_scale}.")
    if activation_scale <= 0.0:
        raise ValueError("Conv activation scale must be positive.")
    if multiplier <= 0 or right_shift < 0 or right_shift > 63:
        raise ValueError("Invalid Conv requantization multiplier/right shift.")
    if params.get("parameter_count") != 210:
        raise ValueError("quantization_params.json does not declare 210 parameters.")

    return params, arrays  # Kembalikan kamus metadata & array bobot/bias


def requantize_conv_accumulator(  # Menjalankan ReLU + perkalian fixed-point + shift + clip [0, 127]
    conv_accumulator: int, multiplier: int, right_shift: int
) -> int:
    """Jalankan ReLU lalu terapkan multiplier/shift integer dan batasi ke [0, 127].

    Contoh: jika conv_accumulator = 10000, M = 4553684, shift = 31:
    - ReLU(10000) = 10000 (kalau negatif, misal -500, jadi 0)
    - product = 10000 * 4553684 = 45536840000 (butuh 64-bit)
    - round_divide_ties_to_even(45536840000, 2^31) = 21 -> aman di [0, 127]
    """
    conv_accumulator = check_int32(conv_accumulator, "Conv accumulator")  # Pastikan input muat di INT32

    # ReLU dilakukan saat masih dalam domain accumulator INT32, sebelum requantization
    relu_accumulator = max(0, conv_accumulator)
    product = relu_accumulator * multiplier  # Kalikan nilai nonnegatif dengan multiplier (hasil bisa > 32-bit)

    if product < INT64_MIN or product > INT64_MAX:  # Pastikan hasil perkalian muat di signed INT64
        raise OverflowError("Conv requantization intermediate exceeds signed INT64.")

    rounded = round_divide_ties_to_even(product, 1 << right_shift)  # Bagi 2^31 dengan pembulatan ties-to-even
    return min(127, max(0, rounded))  # Saturasi/potong agar pasti di rentang [0, 127]


def conv_integer(  # Menjalankan layer Convolution 3x3 (2 filter) murni pakai integer
    input_q: np.ndarray,
    conv_weights: np.ndarray,
    conv_bias: np.ndarray,
    multiplier: int,
    right_shift: int,
) -> tuple[np.ndarray, np.ndarray]:
    """Menghitung 2 filter Conv 3x3 (tanpa padding) dan mengembalikan aktivasi INT8 + accumulator INT32."""
    if input_q.shape != (8, 8) or input_q.dtype != np.int8:  # Validasi input harus 8x8 INT8
        raise ValueError("Conv input must be an INT8 array with shape (8,8).")

    activations = np.zeros((2, 6, 6), dtype=np.int8)   # Penampung output aktivasi akhir [2, 6, 6] INT8
    accumulators = np.zeros((2, 6, 6), dtype=np.int32)  # Penampung hasil MAC mentah [2, 6, 6] INT32

    for out_channel in range(2):  # Loop 2 filter Conv (Filter 0 dan Filter 1)
        for out_y in range(6):    # Loop baris output 0..5
            for out_x in range(6):  # Loop kolom output 0..5
                acc = int(conv_bias[out_channel])  # Mulai accumulator dengan nilai bias INT32 filter ini

                for kernel_y in range(3):    # Loop baris kernel 3x3 (0..2)
                    for kernel_x in range(3):  # Loop kolom kernel 3x3 (0..2)
                        # Ambil 1 piksel input INT8 dari jendela 3x3
                        input_value = int(input_q[out_y + kernel_y, out_x + kernel_x])
                        # Ambil 1 bobot filter INT8 yang berpasangan
                        weight_value = int(
                            conv_weights[out_channel, 0, kernel_y, kernel_x]
                        )
                        product = input_value * weight_value  # Perkalian INT8 x INT8 (maks +-16.129)

                        # Hasil perkalian INT8 x INT8 wajib muat di signed INT16 (-32768..32767)
                        if product < -32768 or product > 32767:
                            raise OverflowError("Conv product exceeds signed INT16.")
                        acc += product  # Akumulasikan hasil kali ke dalam acc

                acc = check_int32(acc, "Conv accumulator")  # Pastikan jumlah 9 MAC + bias aman di INT32
                accumulators[out_channel, out_y, out_x] = acc  # Simpan accumulator mentah (untuk trace/debug)
                # Jalankan ReLU + requantization fixed-point -> simpan hasil INT8 [0..127]
                activations[out_channel, out_y, out_x] = requantize_conv_accumulator(
                    acc, multiplier, right_shift
                )

    return activations, accumulators  # Kembalikan peta fitur INT8 [2,6,6] dan accumulator INT32 [2,6,6]


def maxpool_integer(conv_activations: np.ndarray) -> np.ndarray:  # Menjalankan MaxPool 2x2 stride 2
    """MaxPool 2x2 dengan stride 2, mempertahankan skala aktivasi INT8.

    Contoh: dari area 2x2 [[12, 45], [30, 8]] -> diambil nilai terbesar = 45.
    Ukuran [2, 6, 6] menyusut menjadi [2, 3, 3].
    """
    if conv_activations.shape != (2, 6, 6) or conv_activations.dtype != np.int8:
        raise ValueError("MaxPool input must have INT8 shape (2,6,6).")

    pooled = np.empty((2, 3, 3), dtype=np.int8)  # Penampung hasil MaxPool [2, 3, 3] INT8
    for channel in range(2):  # Loop channel 0 dan 1
        for y in range(3):    # Loop baris output 0..2
            for x in range(3):  # Loop kolom output 0..2
                # Ambil blok 2x2 dari posisi (y*2 .. y*2+1, x*2 .. x*2+1)
                block = conv_activations[
                    channel, y * 2 : y * 2 + 2, x * 2 : x * 2 + 2
                ]
                pooled[channel, y, x] = np.max(block)  # Simpan nilai terbesar dari blok 2x2 tersebut
    return pooled  # Kembalikan hasil [2, 3, 3] INT8


def flatten_nchw(pooled: np.ndarray) -> np.ndarray:  # Meratakan [2, 3, 3] jadi 18 fitur berurutan
    """Meratakan [C, 3, 3] dengan urutan channel-major: indeks = c*9 + y*3 + x.

    Contoh: indeks 0..8 adalah milik channel 0 (3x3), indeks 9..17 milik channel 1 (3x3).
    Urutan ini wajib sama persis dengan torch.nn.Flatten agar cocok dengan bobot FC.
    """
    if pooled.shape != (2, 3, 3) or pooled.dtype != np.int8:
        raise ValueError("Flatten input must be INT8 shape (2,3,3).")
    return pooled.reshape(18).copy()  # Ubah shape (2,3,3) menjadi 1D (18,) dengan urutan C-major


def fully_connected_integer(  # Menjalankan layer Fully Connected (18 fitur -> 10 skor INT32)
    features: np.ndarray,
    fc_weights: np.ndarray,
    fc_bias: np.ndarray,
) -> np.ndarray:
    """Menghitung 10 skor signed INT32 dari 18 fitur INT8."""
    if features.shape != (18,) or features.dtype != np.int8:  # Wajib 18 fitur INT8
        raise ValueError("FC input must contain 18 INT8 features.")
    scores = np.empty(10, dtype=np.int32)  # Penampung 10 skor kelas (0..9) bertipe INT32

    for output_class in range(10):  # Loop untuk masing-masing angka 0..9
        acc = int(fc_bias[output_class])  # Mulai dengan bias INT32 untuk kelas ini
        for feature_index in range(18):  # Loop ke-18 fitur hasil Flatten
            # Kalikan fitur INT8 dengan bobot FC INT8
            product = int(features[feature_index]) * int(
                fc_weights[output_class, feature_index]
            )
            if product < -32768 or product > 32767:  # Pastikan hasil kali muat di INT16
                raise OverflowError("FC product exceeds signed INT16.")
            acc += product  # Jumlahkan ke accumulator kelas ini
        scores[output_class] = check_int32(acc, "FC accumulator")  # Simpan skor akhir INT32

    return scores  # Kembalikan array 10 skor INT32


def argmax_first(scores: np.ndarray) -> int:  # Memilih kelas dengan skor tertinggi
    """Mencari indeks skor terbesar; jika seri, pilih indeks terkecil (seperti NumPy/PyTorch).

    Contoh: scores = [100, 500, 500, -20, ...] -> skor tertinggi 500, dipilih indeks 1 (bukan 2).
    """
    if scores.shape != (10,):  # Wajib tepat 10 skor
        raise ValueError(f"Expected 10 class scores, got shape {scores.shape}.")
    best_index = 0  # Anggap kelas 0 sebagai pemenang sementara
    best_score = int(scores[0])  # Simpan skor kelas 0
    for index in range(1, 10):  # Bandingkan dengan kelas 1 sampai 9
        score = int(scores[index])
        if score > best_score:  # Hanya ganti jika BENAR-BENAR lebih besar (>), sehingga seri tetap pilih indeks awal
            best_score = score
            best_index = index
    return best_index  # Kembalikan prediksi angka 0..9


def integer_inference(  # Menjalankan 1 kali prediksi lengkap dari gambar 8x8 -> angka 0..9
    pixel_image: np.ndarray,
    arrays: dict[str, np.ndarray],
    params: dict[str, Any],
    return_trace: bool = False,
):
    """Menjalankan satu kali inference CNN full-integer; opsional mengembalikan jejak tiap layer."""
    input_q = quantize_input_image(pixel_image)  # Langkah 1: ubah piksel 0..16 -> INT8 0..127

    requant = params["conv"]["requantization"]  # Ambil multiplier (4553684) dan shift (31)
    conv_q, conv_acc = conv_integer(  # Langkah 2 & 3: Conv 3x3 + ReLU + Requantization
        input_q,
        arrays["conv_weights"],
        arrays["conv_bias"],
        int(requant["multiplier"]),
        int(requant["right_shift"]),
    )
    pooled_q = maxpool_integer(conv_q)  # Langkah 4: MaxPool 2x2 -> [2, 3, 3] INT8
    features_q = flatten_nchw(pooled_q)  # Langkah 5: Flatten -> 18 fitur INT8
    scores = fully_connected_integer(  # Langkah 6: Fully Connected -> 10 skor INT32
        features_q, arrays["fc_weights"], arrays["fc_bias"]
    )
    predicted_class = argmax_first(scores)  # Langkah 7: Argmax -> pilih kelas 0..9

    if not return_trace:  # Jika tidak butuh data perantara, langsung kembalikan kelas & skor
        return predicted_class, scores

    trace = {  # Simpan seluruh nilai perantara tiap layer (berguna untuk debugging RTL nanti)
        "input_int8": input_q,
        "conv_accumulator_int32": conv_acc,
        "conv_relu_requant_int8": conv_q,
        "maxpool_int8": pooled_q,
        "flatten_int8": features_q,
        "fc_scores_int32": scores,
    }
    return predicted_class, scores, trace


def run_self_tests() -> dict:  # Menguji fungsi-fungsi aritmetika integer dengan kasus uji buatan
    """Menjalankan unit test deterministik pada aritmetika integer dan bentuk tensor."""
    rounding_cases = [  # 7 kasus uji pembulatan ties-to-even (positif & negatif)
        (1, 2, 0),    # 0.5 -> genap 0
        (3, 2, 2),    # 1.5 -> genap 2
        (5, 2, 2),    # 2.5 -> genap 2
        (7, 2, 4),    # 3.5 -> genap 4
        (-1, 2, 0),   # -0.5 -> genap 0
        (-3, 2, -2),  # -1.5 -> genap -2
        (-5, 2, -2),  # -2.5 -> genap -2
    ]
    for numerator, denominator, expected in rounding_cases:  # Uji setiap kasus satu per satu
        actual = round_divide_ties_to_even(numerator, denominator)
        if actual != expected:
            raise AssertionError(
                f"Rounding self-test failed: {numerator}/{denominator} "
                f"gave {actual}, expected {expected}."
            )

    test_image = np.full((8, 8), 8, dtype=np.int64)  # Buat gambar uji 8x8 berisi angka 8 semua
    input_q = quantize_input_image(test_image)  # 8 * 127 / 16 = 63.5 -> ties-to-even harus jadi 64
    if np.any(input_q != 64):
        raise AssertionError("Input quantization tie-to-even self-test failed.")

    # Uji jaringan serba nol: semua output harus 0, dan seri 10 kelas harus memilih kelas 0
    synthetic_arrays = {
        "conv_weights": np.zeros((2, 1, 3, 3), dtype=np.int8),
        "conv_bias": np.zeros((2,), dtype=np.int32),
        "fc_weights": np.zeros((10, 18), dtype=np.int8),
        "fc_bias": np.zeros((10,), dtype=np.int32),
    }
    synthetic_params = {
        "conv": {"requantization": {"multiplier": 4553684, "right_shift": 31}}
    }
    predicted, scores, trace = integer_inference(
        test_image, synthetic_arrays, synthetic_params, return_trace=True
    )
    if predicted != 0 or np.any(scores != 0):  # Semua skor 0 -> pemenang harus kelas 0
        raise AssertionError("Zero-network / Argmax deterministic self-test failed.")
    if trace["conv_relu_requant_int8"].shape != (2, 6, 6):  # Cek shape Conv
        raise AssertionError("Conv output shape self-test failed.")
    if trace["maxpool_int8"].shape != (2, 3, 3):  # Cek shape MaxPool
        raise AssertionError("MaxPool output shape self-test failed.")
    if trace["flatten_int8"].shape != (18,):  # Cek shape Flatten
        raise AssertionError("Flatten output shape self-test failed.")

    return {  # Kembalikan ringkasan hasil self-test
        "rounding_cases_passed": len(rounding_cases),
        "input_quantization_passed": True,
        "zero_network_inference_passed": True,
        "argmax_tie_breaking": "first / lowest class index",
        "tensor_shapes_passed": True,
    }


def load_test_partition():  # Mengambil 360 gambar data uji (20%) yang sama persis dengan Tahap 2B
    """Mengembalikan partisi data uji deterministik yang sama dengan Tahap 2B."""
    digits = load_digits()  # Muat dataset Digits (nilai piksel asli 0..16, belum dibagi 16)
    images = digits.images  # Bentuk [1797, 8, 8]
    labels = digits.target.astype(np.int64)  # Label 0..9

    x_train, x_test, y_train, y_test = train_test_split(  # Bagi 80/20 dengan seed=42 & stratify=labels
        images,
        labels,
        test_size=TEST_SIZE,
        random_state=SEED,
        stratify=labels,
    )
    if len(x_train) != 1437 or len(x_test) != 360:  # Pastikan jumlah data latih=1437 & uji=360
        raise RuntimeError(
            f"Unexpected dataset split: train={len(x_train)}, test={len(x_test)}."
        )
    return x_test, y_test  # Kembalikan hanya data uji (360 gambar & 360 label)


def write_golden_outputs(  # Menjalankan inference ke 360 gambar uji & menulis CSV + laporan JSON
    images: np.ndarray,
    labels: np.ndarray,
    arrays: dict[str, np.ndarray],
    params: dict[str, Any],
):
    """Menghasilkan file prediksi, 360 test vector input INT8 untuk hardware, dan laporan JSON."""
    OUTPUT_PREDICTIONS.parent.mkdir(parents=True, exist_ok=True)  # Pastikan folder quantized/ ada

    # Buat nama kolom pixel_00 .. pixel_63 untuk 64 piksel gambar 8x8
    pixel_headers = [f"pixel_{index:02d}" for index in range(64)]
    # Buat nama kolom file prediksi: index, label asli, prediksi, benar/salah, dan score_0..score_9
    prediction_headers = [
        "sample_index",
        "true_label",
        "predicted_label",
        "correct",
    ] + [f"score_{index}" for index in range(10)]

    total = len(images)  # 360 gambar
    correct = 0  # Penghitung tebakan benar
    min_score = INT32_MAX  # Pelacak skor FC terendah yang muncul
    max_score = INT32_MIN  # Pelacak skor FC tertinggi yang muncul
    min_activation = 127   # Pelacak aktivasi Conv terendah yang muncul
    max_activation = 0     # Pelacak aktivasi Conv tertinggi yang muncul

    # Buka dua file CSV sekaligus: satu untuk prediksi+skor, satu untuk test vector RTL
    with OUTPUT_PREDICTIONS.open("w", newline="", encoding="utf-8") as predictions_file, \
         OUTPUT_VECTORS.open("w", newline="", encoding="utf-8") as vectors_file:

        prediction_writer = csv.writer(predictions_file)
        vector_writer = csv.writer(vectors_file)
        prediction_writer.writerow(prediction_headers)  # Tulis baris header file prediksi
        vector_writer.writerow(  # Tulis baris header file test vector
            ["sample_index", "true_label"] + pixel_headers + ["expected_class"]
        )

        for sample_index, (image, label) in enumerate(zip(images, labels)):  # Loop semua 360 gambar test
            predicted, scores, trace = integer_inference(  # Jalankan inference integer lengkap
                image, arrays, params, return_trace=True
            )
            label = int(label)
            is_correct = int(predicted == label)  # 1 jika tebakan cocok dengan label asli, 0 jika salah
            correct += is_correct

            # Perbarui nilai min/max skor FC dan aktivasi Conv yang teramati
            min_score = min(min_score, int(np.min(scores)))
            max_score = max(max_score, int(np.max(scores)))
            min_activation = min(
                min_activation, int(np.min(trace["conv_relu_requant_int8"]))
            )
            max_activation = max(
                max_activation, int(np.max(trace["conv_relu_requant_int8"]))
            )

            quantized_pixels = trace["input_int8"].reshape(64)  # Ratakan 8x8 INT8 jadi 64 piksel berurutan
            # Tulis 1 baris test vector: index, label asli, 64 piksel INT8, expected_class
            vector_writer.writerow(
                [sample_index, label]
                + [int(value) for value in quantized_pixels]
                + [predicted]
            )
            # Tulis 1 baris prediksi: index, label asli, predicted, correct, dan 10 skor INT32
            prediction_writer.writerow(
                [sample_index, label, predicted, is_correct]
                + [int(value) for value in scores]
            )

    report = {  # Susun metadata dan ringkasan validasi untuk integer_golden_report.json
        "stage": "2C.4",
        "description": "Integer-only Tiny CNN golden reference and hardware test vectors",
        "integer_inference_only": True,
        "floating_point_used_in_inference": False,
        "dataset": "scikit-learn Digits",
        "split": {
            "method": "80/20 stratified train_test_split",
            "random_state": SEED,
            "training_samples": 1437,
            "test_samples": total,
            "test_partition_used_for_calibration": False,
        },
        "architecture": {
            "input": [8, 8],
            "conv": {"filters": 2, "kernel": [3, 3], "stride": 1, "padding": 0},
            "conv_output": [2, 6, 6],
            "relu_output_dtype": "int8",
            "maxpool": {"kernel": [2, 2], "stride": 2},
            "pool_output": [2, 3, 3],
            "flatten_features": 18,
            "flatten_order": "channel-major NCHW: index = channel*9 + y*3 + x",
            "fc": {"input_features": 18, "output_classes": 10},
        },
        "arithmetic": {
            "input": "signed INT8 values [0,127]",
            "weights": "signed INT8 values [-127,127]",
            "product": "signed INT16",
            "bias": "signed INT32",
            "accumulator": "signed INT32",
            "conv_requantization": params["conv"]["requantization"],
            "rounding": "exact integer round-to-nearest, ties-to-even",
            "saturation": "Conv+ReLU quantized activation clipped to [0,127]",
            "argmax_tie_breaking": "first / lowest class index",
        },
        "validation": {
            "samples_processed": total,
            "predictions_written": total,
            "golden_vectors_written": total,
            "conv_activation_quantized_range": [
                min_activation,
                max_activation,
            ],
            "fc_score_range": [min_score, max_score],
            "all_outputs_int32": True,
            "output_accuracy_evaluation_deferred_to_stage_2C.5": True,
        },
        "outputs": {
            "predictions": OUTPUT_PREDICTIONS.name,
            "test_vectors": OUTPUT_VECTORS.name,
        },
        "note": (
            "Correct/incorrect labels are included for traceability, but formal "
            "FP32-versus-INT8 accuracy comparison belongs to Stage 2C.5."
        ),
    }
    OUTPUT_REPORT.write_text(json.dumps(report, indent=2), encoding="utf-8")  # Simpan laporan JSON
    return report  # Kembalikan dictionary report


def main():  # Fungsi utama yang mengatur parsing argumen, self-test, dan eksekusi golden model
    parser = argparse.ArgumentParser(  # Siapkan parser argumen command-line
        description="Run integer-only Tiny CNN inference and export golden test vectors."
    )
    parser.add_argument(  # Tambahkan opsi --self-test
        "--self-test",
        action="store_true",
        help="Run integer arithmetic and synthetic datapath unit tests, then exit.",
    )
    args = parser.parse_args()  # Baca argumen yang diketik user di terminal

    self_test_results = run_self_tests()  # Selalu jalankan self-test lebih dulu sebelum inference
    print("Integer arithmetic self-tests: PASS")
    print(json.dumps(self_test_results, indent=2))

    if args.self_test:  # Jika user hanya menjalankan --self-test, berhenti di sini
        return

    params, arrays = load_integer_parameters()  # Muat bobot .npy & parameter kuantisasi
    images, labels = load_test_partition()  # Muat 360 gambar uji

    report = write_golden_outputs(images, labels, arrays, params)  # Jalankan inference & ekspor file output
    print("=" * 72)
    print("Stage 2C.4 — Integer Golden Model")
    print("=" * 72)
    print(f"Integer parameters       : 210/210")
    print(f"Test samples processed   : {report['validation']['samples_processed']}")
    print(f"Conv output shape        : (2, 6, 6)")
    print(f"MaxPool output shape     : (2, 3, 3)")
    print(f"Flatten features         : 18")
    print(f"FC scores                : 10 x INT32")
    print(f"Conv activation range    : {report['validation']['conv_activation_quantized_range']}")
    print(f"FC score range           : {report['validation']['fc_score_range']}")
    print("-" * 72)
    print(f"Predictions CSV          : {OUTPUT_PREDICTIONS}")
    print(f"Golden test vectors CSV  : {OUTPUT_VECTORS}")
    print(f"Golden report JSON       : {OUTPUT_REPORT}")
    print("Integer Golden Model PASS: all test vectors generated.")
    print("Note: FP32-vs-INT8 accuracy comparison is reserved for Stage 2C.5.")


if __name__ == "__main__":  # Jalankan main() hanya jika file ini dieksekusi langsung
    main()
