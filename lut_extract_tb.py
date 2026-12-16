"""
Extract a static (a,w) -> corrected_product LUT from the error_recovery RTL,
at steady-state (converged) weights, for use with ApproxTorch-style CNN substitution.

Run this as an additional cocotb test in the same session as your existing testbench.
"""
import cocotb
from cocotb.triggers import Timer, FallingEdge, RisingEdge
from cocotb.clock import Clock
import numpy as np


def to_signed_16(val):
    val = val & 0xFFFF
    return val - 0x10000 if val >= 0x8000 else val


@cocotb.test()
async def extract_lut_test(dut):
    """Warm up LMS weights on representative data, freeze them, then sweep full 256x256 LUT."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    for approx_bits in [0, 1, 2, 3, 4, 5]:
        dut.rst_n.value = 0
        dut.hist_update_en.value = 0
        dut.actual_error.value = 0
        await Timer(20, unit="ns")
        dut.rst_n.value = 1
        await FallingEdge(dut.clk)

        # --- Warm-up phase: drive representative (e.g. uniform random) data with
        # hist_update_en=1 so weights converge, exactly as in your accuracy sweep ---
        np.random.seed(42)
        WARMUP_SAMPLES = 5000
        a_warm = np.random.randint(-128, 128, size=WARMUP_SAMPLES, dtype=np.int32)
        w_warm = np.random.randint(-128, 128, size=WARMUP_SAMPLES, dtype=np.int32)
        last_err = 0

        dut.a_approx_bits.value = approx_bits
        dut.w_approx_bits.value = approx_bits

        for i in range(WARMUP_SAMPLES):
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

        # --- Freeze weights: stop hist_update_en so w0/w1/w2 stop adapting ---
        dut.hist_update_en.value = 0

        # --- Sweep full 256x256 grid at frozen weights ---
        lut = np.zeros((256, 256), dtype=np.int32)
        for a8 in range(256):
            for w8 in range(256):
                dut.a.value = a8
                dut.w.value = w8
                # actual_error/history frozen; corrected_product still reflects
                # frozen weights * frozen error history + current raw_product
                await RisingEdge(dut.clk)
                await Timer(100, unit="ps")
                post_str = str(dut.product.value).lower()
                post = 0 if ('x' in post_str or 'z' in post_str) else int(dut.product.value) & 0xFFFF
                lut[a8, w8] = post
                await FallingEdge(dut.clk)

        np.save(f"lut_approxbits_{approx_bits}.npy", lut)
        print(f"[LUT] Saved lut_approxbits_{approx_bits}.npy")
