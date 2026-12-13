"""Tahap 3.3.2: Mengekspor seluruh 360 test vector RTL (.mem) dari Integer Golden Model.

Script ini menjalankan integer_inference(..., return_trace=True) pada 360 gambar uji,
lalu mengekspor setiap tahap (input, conv_acc, conv_activation, maxpool, fc_scores, classes)
ke format hexadecimal two's complement (.mem) di tb/test_vectors/ untuk $readmemh.
"""

import sys
from pathlib import Path  # Mengimpor Path untuk mengelola alamat folder/file lintas OS

BASE_DIR = Path(__file__).resolve().parent
ROOT_DIR = BASE_DIR.parent
sys.path.insert(0, str(ROOT_DIR / "tb"))

import numpy as np  # Mengimpor NumPy untuk meratakan tensor (C-order)

# Mengambil fungsi-fungsi dari Integer Golden Model (Tahap 2C.4) dan konverter HEX (Tahap 2C.6)
from export_weights_mem import signed_to_hex
from golden_model import (
    integer_inference,
    load_integer_parameters,
    load_test_partition,
)

VECTORS_DIR = ROOT_DIR / "tb" / "test_vectors"


def main():
    """Menjalankan inference integer pada 360 sampel uji dan mengekspor 6 file .mem."""
    params, arrays = load_integer_parameters()  # Muat bobot INT8/INT32 & skala kuantisasi
    images, _labels = load_test_partition()  # Muat 360 gambar uji (8x8 piksel 0..16)

    VECTORS_DIR.mkdir(parents=True, exist_ok=True)

    # List penampung baris HEX untuk masing-masing dari 6 file .mem
    input_lines = []            # 360 * 64 = 23.040 baris (8-bit signed HEX)
    conv_acc_lines = []         # 360 * 72 = 25.920 baris (32-bit signed HEX)
    conv_act_lines = []         # 360 * 72 = 25.920 baris (8-bit signed HEX)
    pool_lines = []             # 360 * 18 = 6.480 baris (8-bit signed HEX)
    fc_score_lines = []         # 360 * 10 = 3.600 baris (32-bit signed HEX)
    class_lines = []            # 360 baris (8-bit HEX 00..09)

    for image in images:  # Loop seluruh 360 gambar uji secara berurutan
        predicted_class, scores, trace = integer_inference(
            image, arrays, params, return_trace=True
        )

        # 1. Input 8x8 INT8 -> 64 word (row-major: y*8 + x)
        for v in trace["input_int8"].reshape(-1, order="C"):
            input_lines.append(signed_to_hex(int(v), 8))

        # 2. Raw Conv accumulator [2, 6, 6] INT32 -> 72 word (oc*36 + out_y*6 + out_x)
        for v in trace["conv_accumulator_int32"].reshape(-1, order="C"):
            conv_acc_lines.append(signed_to_hex(int(v), 32))

        # 3. Conv + ReLU + Requantization [2, 6, 6] INT8 -> 72 word
        for v in trace["conv_relu_requant_int8"].reshape(-1, order="C"):
            conv_act_lines.append(signed_to_hex(int(v), 8))

        # 4. MaxPool [2, 3, 3] INT8 -> 18 word (c*9 + y*3 + x)
        for v in trace["maxpool_int8"].reshape(-1, order="C"):
            pool_lines.append(signed_to_hex(int(v), 8))

        # 5. FC scores [10] INT32 -> 10 word
        for v in scores.reshape(-1, order="C"):
            fc_score_lines.append(signed_to_hex(int(v), 32))

        # 6. Expected class 0..9 -> 1 word (2-digit HEX: 00..09)
        class_lines.append(f"{int(predicted_class):02X}")

    # Tulis keenam file .mem ke tb/test_vectors/
    outputs = {
        "input_images.mem": input_lines,
        "expected_conv_acc.mem": conv_acc_lines,
        "expected_conv_activation.mem": conv_act_lines,
        "expected_pool.mem": pool_lines,
        "expected_fc_scores.mem": fc_score_lines,
        "expected_classes.mem": class_lines,
    }
    for filename, lines in outputs.items():
        (VECTORS_DIR / filename).write_text("\n".join(lines) + "\n", encoding="utf-8")

    print("=" * 72)
    print("Stage 3.3.2 — Export RTL Test Vectors (.mem)")
    print("=" * 72)
    print(f"Samples exported : {len(images)}")
    for filename, lines in outputs.items():
        print(f"{filename:28s} : {len(lines):6d} words")
    print(f"Output directory : {VECTORS_DIR}")
    print("RTL Test Vectors PASS: ready for SystemVerilog testbenches.")


if __name__ == "__main__":
    main()
