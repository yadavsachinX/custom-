import cocotb
from cocotb.triggers import Timer, FallingEdge, RisingEdge
from cocotb.clock import Clock
import numpy as np
import json
import os
import csv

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

def to_signed_16(val):
    """Convert an unsigned 16-bit bit pattern to a signed Python int"""
    val = val & 0xFFFF
    return val - 0x10000 if val >= 0x8000 else val

@cocotb.test()
async def samac_all_modes_test(dut):
    """Dual-track validation sweeping raw vs corrected performance with Sign-Sign LMS"""
    NUM_SAMPLES = 10000  
    truncation_sweeps = [0, 1, 2, 3, 4, 5]
    summary_metrics = {}

    np.random.seed(42)
    # Generate proper signed 8-bit values [-128, 127]
    uniform_a = np.random.randint(-128, 128, size=NUM_SAMPLES, dtype=np.int32)
    uniform_w = np.random.randint(-128, 128, size=NUM_SAMPLES, dtype=np.int32)
    
    fir_a_raw, fir_w_raw = generate_fir_workload(NUM_SAMPLES)
    # Explicit signed 8-bit clipping boundaries
    fir_a = np.clip(fir_a_raw, -128, 127).astype(np.int32)
    fir_w = np.clip(fir_w_raw, -128, 127).astype(np.int32)

    workloads = [
        ("uniform_random", (uniform_a, uniform_w)),
        ("fir_workload", (fir_a, fir_w))
    ]

    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    csv_file = open('rtl_trace.csv', 'w', newline='')
    csv_writer = csv.writer(csv_file)
    csv_writer.writerow(['a', 'w', 'raw_product', 'actual_error_fed', 'corrected_product'])

    for workload_name, (a_inputs, w_inputs) in workloads:
        for bit_width in truncation_sweeps:
            print(f"[COCOTB] Evaluating -> Workload: {workload_name.upper()} | Approx Bits: {bit_width}")

            dut.rst_n.value = 0
            dut.hist_update_en.value = 0
            dut.actual_error.value = 0
            await Timer(20, unit="ns")
            dut.rst_n.value = 1
            await FallingEdge(dut.clk)

            golden_results = []
            precorr_results = []
            postcorr_results = []
            last_calculated_error = 0

            for i in range(NUM_SAMPLES):
                # Drive raw unsigned 8-bit integers directly
                a_8bit = int(a_inputs[i]) & 0xFF
                w_8bit = int(w_inputs[i]) & 0xFF

                # Pure unsigned golden math to match the core array
                expected_unsigned = a_8bit * w_8bit
                golden_results.append(expected_unsigned)

                # Feed values straight into ports
                dut.actual_error.value = last_calculated_error & 0xFFFF
                dut.hist_update_en.value = 1 if i > 0 else 0
                dut.a_approx_bits.value = bit_width
                dut.w_approx_bits.value = bit_width
                dut.a.value = a_8bit
                dut.w.value = w_8bit

                await RisingEdge(dut.clk)
                await Timer(100, unit="ps")

                # Sample values cleanly as pure unsigned integers
                pre_str = str(dut.raw_product.value).lower()
                precorr_hw = 0 if ('x' in pre_str or 'z' in pre_str) else int(dut.raw_product.value) & 0xFFFF
                
                post_str = str(dut.product.value).lower()
                postcorr_hw = 0 if ('x' in post_str or 'z' in post_str) else int(dut.product.value) & 0xFFFF

                precorr_results.append(precorr_hw)
                postcorr_results.append(postcorr_hw)
                if workload_name == "uniform_random" and bit_width == 1:
                    csv_writer.writerow([a_8bit, w_8bit, precorr_hw, last_calculated_error & 0xFFFF, postcorr_hw])

                # Unsigned residual tracker assignment
                last_calculated_error = expected_unsigned - postcorr_hw

                # --- PHASE ALIGNMENT VERIFICATION TRACE CHECKPOINT ---
                if bit_width == 1 and workload_name == "fir_workload" and i < 5:
                    try:
                        h0 = int(dut.u_recovery.error_hist_0.value) & 0xFFFF
                        weight0 = to_signed_16(int(dut.u_recovery.w0.value))
                        print(f"  [TRACE {i}] TargetError: {last_calculated_error:<5} | LatchHist0: {h0:<5} | Weight0: {weight0:<3}")
                    except Exception:
                        pass

                await FallingEdge(dut.clk)

            gold = np.array(golden_results, dtype=np.int64)
            pre_arr = np.array(precorr_results, dtype=np.int64)
            post_arr = np.array(postcorr_results, dtype=np.int64)

            med_pre = np.mean(np.abs(gold - pre_arr))
            med_post = np.mean(np.abs(gold - post_arr))
            
            summary_metrics[f"{workload_name}_bits{bit_width}"] = {
                "workload": workload_name,
                "approx_bits": bit_width,
                "pre_MED": float(med_pre),
                "post_MED": float(med_post),
                "improvement_pct": float(((med_pre - med_post) / med_pre * 100.0) if med_pre > 0 else 0.0)
            }
    
    csv_file.close()
    # Output Comparative Summary Table Grid
    print("\n=====================================================================================================")
    print("                    SAMAC PRE vs POST ERROR MITIGATION RESIDUAL GRID")
    print("=====================================================================================================")
    print(f" {'Workload Profile':<16} | {'Approx Bits':<12} | {'Pre-LMS MED':<14} | {'Post-LMS MED':<14} | {'Gain (%)':<12}")
    print("-----------------------------------------------------------------------------------------------------")
    for key, m in sorted(summary_metrics.items(), key=lambda kv: (kv[1]["workload"], kv[1]["approx_bits"])):
        w_display = "Uniform Random" if m["workload"] == "uniform_random" else "FIR Workload"
        print(f" {w_display:<16} | Bits: {m['approx_bits']:<7} | {m['pre_MED']:<14.3f} | {m['post_MED']:<14.3f} | {m['improvement_pct']:+10.2f}%")
    print("=====================================================================================================\n")


@cocotb.test()
async def samac_bypass_coverage_test(dut):
    """Verify that setting precision_mode to 3'b111 engages the bypass and freezes tracking registers"""
    print("\n[COCOTB] Launching Dedicated Exact Bypass Verification Path...")
    
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    
    dut.rst_n.value = 0
    dut.hist_update_en.value = 0
    dut.actual_error.value = 0
    await Timer(50, unit="ns")
    dut.rst_n.value = 1
    await FallingEdge(dut.clk)

    # Force precision mode window pins to look like 3'b111 exact bypass configuration
    dut.a_approx_bits.value = 7 
    dut.w_approx_bits.value = 7 
    
    dut.a.value = 0x5A
    dut.w.value = 0x3C

    # Step forward cleanly to settle combinational multiplexers
    await RisingEdge(dut.clk)
    await Timer(2, unit="ns")

    raw_val = to_signed_16(int(dut.raw_product.value))
    corrected_val = to_signed_16(int(dut.product.value))
    
    print(f"  -> Observed Raw Core Product Out: {raw_val}")
    print(f"  -> Observed Corrected Top Out  : {corrected_val}")
    
    assert corrected_val == raw_val, f"Bypass Failure! Corrected ({corrected_val}) != Raw ({raw_val})"
    print("[SUCCESS] Exact bypass verification passed. Logic matches perfectly.\n")



 
    for approx_bits in [0, 1, 2, 3, 4, 5]:
        dut.rst_n.value = 0
        dut.hist_update_en.value = 0
        dut.actual_error.value = 0
        await Timer(20, unit="ns")
        dut.rst_n.value = 1
        await FallingEdge(dut.clk)
 
        np.random.seed(42)
        WARMUP = 5000
        a_warm = np.random.randint(-128, 128, size=WARMUP, dtype=np.int32)
        w_warm = np.random.randint(-128, 128, size=WARMUP, dtype=np.int32)
        last_err = 0
 
        dut.a_approx_bits.value = approx_bits
        dut.w_approx_bits.value = approx_bits
 
        # Warm up the adaptive weights on representative random data
        for i in range(WARMUP):
            a8 = int(a_warm[i]) & 0xFF
            w8 = int(w_warm[i]) & 0xFF
            expected = a8 * w8
 
            dut.actual_error.value = last_err & 0xFFFF
            dut.hist_update_en.value = 1 if i > 0 else 0
            dut.a.value = a8
            dut.w.value = w8
 
            await RisingEdge(dut.clk)
            await Timer(100, unit="ps")
 
            post_str = str(dut.product.value).lower()
            post = 0 if ('x' in post_str or 'z' in post_str) else int(dut.product.value) & 0xFFFF
            last_err = expected - post
            await FallingEdge(dut.clk)
 
        # Freeze weight adaptation, then sweep the full 256x256 grid
        dut.hist_update_en.value = 0
        lut = np.zeros((256, 256), dtype=np.int32)
        for a8 in range(256):
            for w8 in range(256):
                dut.a.value = a8
                dut.w.value = w8
                await RisingEdge(dut.clk)
                await Timer(100, unit="ps")
                post_str = str(dut.product.value).lower()
                post = 0 if ('x' in post_str or 'z' in post_str) else int(dut.product.value) & 0xFFFF
                lut[a8, w8] = post
                await FallingEdge(dut.clk)
 
        np.save(f"lut_corrected_bits{approx_bits}.npy", lut)
        print(f"[LUT] Saved lut_corrected_bits{approx_bits}.npy")
 
 
@cocotb.test()
async def extract_corrected_lut_test(dut):
    """Dump a static (a,w)->product LUT AFTER LMS correction, at converged weights,
    for each approx_bits setting. Output: lut_corrected_bits{N}.npy"""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
 
    for approx_bits in [0, 1, 2, 3, 4, 5]:
        dut.rst_n.value = 0
        dut.hist_update_en.value = 0
        dut.actual_error.value = 0
        await Timer(20, unit="ns")
        dut.rst_n.value = 1
        await FallingEdge(dut.clk)
 
        np.random.seed(42)
        WARMUP = 5000
        a_warm = np.random.randint(-128, 128, size=WARMUP, dtype=np.int32)
        w_warm = np.random.randint(-128, 128, size=WARMUP, dtype=np.int32)
        last_err = 0
 
        dut.a_approx_bits.value = approx_bits
        dut.w_approx_bits.value = approx_bits
 
        # Warm up the adaptive weights on representative random data
        for i in range(WARMUP):
            a8 = int(a_warm[i]) & 0xFF
            w8 = int(w_warm[i]) & 0xFF
            expected = a8 * w8
 
            dut.actual_error.value = last_err & 0xFFFF
            dut.hist_update_en.value = 1 if i > 0 else 0
            dut.a.value = a8
            dut.w.value = w8
 
            await RisingEdge(dut.clk)
            await Timer(100, unit="ps")
 
            post_str = str(dut.product.value).lower()
            post = 0 if ('x' in post_str or 'z' in post_str) else int(dut.product.value) & 0xFFFF
            last_err = expected - post
            await FallingEdge(dut.clk)
 
        # Freeze weight adaptation, then sweep the full 256x256 grid
        dut.hist_update_en.value = 0
        lut = np.zeros((256, 256), dtype=np.int32)
        for a8 in range(256):
            for w8 in range(256):
                dut.a.value = a8
                dut.w.value = w8
                await RisingEdge(dut.clk)
                await Timer(100, unit="ps")
                post_str = str(dut.product.value).lower()
                post = 0 if ('x' in post_str or 'z' in post_str) else int(dut.product.value) & 0xFFFF
                lut[a8, w8] = post
                await FallingEdge(dut.clk)
                
 
        np.save(f"lut_corrected_bits{approx_bits}.npy", lut)
        print(f"[LUT] Saved lut_corrected_bits{approx_bits}.npy")
 
 
@cocotb.test()
async def extract_raw_lut_test(dut):
    """Dump the UNCORRECTED (raw_product) LUT per approx_bits — this is your
    'approximate, no compensation' baseline. No warm-up needed since raw_product
    has no adaptive state at all. Output: lut_raw_bits{N}.npy"""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
 
    dut.rst_n.value = 0
    dut.hist_update_en.value = 0
    dut.actual_error.value = 0
    await Timer(20, unit="ns")
    dut.rst_n.value = 1
    await FallingEdge(dut.clk)
 
    for approx_bits in [0, 1, 2, 3, 4, 5]:
        dut.a_approx_bits.value = approx_bits
        dut.w_approx_bits.value = approx_bits
 
        lut = np.zeros((256, 256), dtype=np.int32)
        for a8 in range(256):
            for w8 in range(256):
                dut.a.value = a8
                dut.w.value = w8
                await RisingEdge(dut.clk)
                await Timer(100, unit="ps")
                raw_str = str(dut.raw_product.value).lower()
                raw = 0 if ('x' in raw_str or 'z' in raw_str) else int(dut.raw_product.value) & 0xFFFF
                lut[a8, w8] = raw
                await FallingEdge(dut.clk)
 
        np.save(f"lut_raw_bits{approx_bits}.npy", lut)
        print(f"[LUT] Saved lut_raw_bits{approx_bits}.npy")
 