import cocotb
from cocotb.triggers import Timer
import numpy as np
import json

def generate_fir_workload(num_samples):
    np.random.seed(42)
    taps = np.array([1, -3, 0, 9, 16, 9, 0, -3, 1]) / 32.0
    t = np.arange(num_samples + len(taps))
    signal = (0.5 * np.sin(2 * np.pi * 0.01 * t) +
              0.3 * np.sin(2 * np.pi * 0.05 * t) +
              0.1 * np.random.randn(len(t)))
    signal_q = np.clip(signal * 20000, -32768, 32767).astype(np.int32)

    activations, weights = [], []
    for i in range(num_samples):
        activations.append(signal_q[i])
        weights.append(int(round(taps[i % len(taps)] * 127)))
    return np.array(activations, dtype=np.int32), np.array(weights, dtype=np.int32)

@cocotb.test()
async def samac_all_modes_test(dut):
    """Sweep truncation depth across workload distributions"""
    NUM_SAMPLES = 100000
    truncation_sweeps = [0, 1, 2, 3, 4, 5, 6, 7]
    summary_metrics = {}

    np.random.seed(42)
    uniform_a = np.random.randint(-32768, 32768, size=NUM_SAMPLES, dtype=np.int32)
    uniform_w = np.random.randint(-32768, 32768, size=NUM_SAMPLES, dtype=np.int32)
    fir_a, fir_w = generate_fir_workload(NUM_SAMPLES)

    workloads = [
        ("uniform_random", (uniform_a, uniform_w)),
        ("fir_workload", (fir_a, fir_w))
    ]

    for workload_name, (a_inputs, w_inputs) in workloads:
        for bit_width in truncation_sweeps:
            print(f"[COCOTB] Processing -> Workload: {workload_name.upper()} | Approx Bits: {bit_width}")

            golden_results = []
            hardware_results = []

            for i in range(NUM_SAMPLES):
                a_8bit = int(a_inputs[i]) & 0xFF
                w_8bit = int(w_inputs[i]) & 0xFF

                dut.a_approx_bits.value = bit_width
                dut.w_approx_bits.value = bit_width
                dut.a.value = a_8bit
                dut.w.value = w_8bit

                await Timer(5, unit="ns")

                raw_bin_str = str(dut.product.value).lower()
                if 'x' in raw_bin_str or 'z' in raw_bin_str:
                    raw_hw_out = 0
                else:
                    raw_hw_out = int(dut.product.value) & 0xFFFF

                hardware_results.append(raw_hw_out)
                expected = (a_8bit * w_8bit) & 0xFFFF
                golden_results.append(expected)

            golden = np.array(golden_results, dtype=np.int64)
            approx = np.array(hardware_results, dtype=np.int64)

            error_distance = np.abs(golden - approx)
            # n=16 output width -- standard NMED convention: MED / (2^n - 1)
            OUTPUT_MAX = 2**16 - 1
            med = np.mean(error_distance)
            nmed = med / OUTPUT_MAX

            valid_mask = golden != 0
            excluded_count = int(np.sum(~valid_mask))
            mred = (np.mean(error_distance[valid_mask] / np.abs(golden[valid_mask])) * 100.0
                    if np.any(valid_mask) else 0.0)
            rmse = np.sqrt(np.mean(error_distance.astype(np.float64)**2))
            mse_pct = np.mean((error_distance.astype(np.float64) / OUTPUT_MAX)**2) * 100.0

            summary_metrics[f"{workload_name}_bits{bit_width}"] = {
                "workload": workload_name,
                "approx_bits": bit_width,
                "num_samples": NUM_SAMPLES,
                "MED": float(med),
                "NMED": float(nmed),
                "NMED_x1e3": float(nmed * 1000),   # literature convention (×10⁻³)
                "MRED_pct": float(mred),
                "RMSE": float(rmse),
                "MSE_pct": float(mse_pct),
                "zero_excluded": excluded_count
            }

    # Dump machine-readable results for the comparison-table script
    with open("samac_mult_sweep_results.json", "w") as f:
        json.dump(summary_metrics, f, indent=2)

    # Keep the human-readable table too
    print("\n===================================================================================================================")
    print("                        SAMAC TRUNCATION-DEPTH SWEEP -- CORE COMBINATIONAL ERROR PROFILE")
    print("===================================================================================================================")
    print(f" Datapoints Processed Per Configuration: {NUM_SAMPLES}")
    print("-------------------------------------------------------------------------------------------------------------------")
    print(f" {'Workload Profile':<16} | {'Approx Bits':<12} | {'MED':<14} | {'NMED (x1e-3)':<14} | {'MRED (%)':<11} | {'RMS-ED':<14}")
    print("-------------------------------------------------------------------------------------------------------------------")
    for key, m in sorted(summary_metrics.items(), key=lambda kv: (kv[1]["workload"], kv[1]["approx_bits"])):
        w_display = "Uniform Random" if m["workload"] == "uniform_random" else "FIR Workload"
        print(f" {w_display:<16} | Bits: {m['approx_bits']:<7} | {m['MED']:<14.3f} | {m['NMED_x1e3']:<14.6f} | {m['MRED_pct']:<11.3f}% | {m['RMSE']:<14.3f}")
    print("===================================================================================================================\n")

    # ... after the print table block ...

    with open("samac_mult_sweep_results.json", "w") as f:
        json.dump(results, f, indent=2)
    print(f"[COCOTB] Results written to samac_mult_sweep_results.json")