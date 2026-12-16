"""
Bit-exact software model of error_recovery.v (magnitude-scaled LMS version,
ERROR_SCALE=6). Mirrors the RTL register updates cycle-for-cycle so it can
replace a static LUT with genuine adaptive, stateful correction during CNN
inference.

MUST be validated against your actual RTL (see validate_against_rtl() below)
on a known input sequence before trusting it for CNN experiments.
"""
import numpy as np

WIDTH = 16
WSHIFT = 8
LEAK_SHIFT = 8
ERROR_SCALE = 6



def s16(x):
    """Truncate to 16-bit two's complement (wraps like Verilog reg [15:0])."""
    x = x & 0xFFFF
    return x - 0x10000 if x & 0x8000 else x


class ErrorRecoveryModel:
    def __init__(self):
        self.error_hist = [0, 0, 0]      # error_hist_0,1,2
        self.w = [0, 0, 0]               # w0,w1,w2
        self.MAX_W = 1 << WSHIFT          # +1.0 in Q8.8
        self.MIN_W = -(1 << WSHIFT)

    def _sign_bit(self, v16):
        return 1 if (v16 & 0x8000) else 0

    def step(self, a8, w8, raw_product, hist_update_en=True):
        """
        a8, w8: 0-255 unsigned inputs (not used directly here, raw_product
                already computed by your approx_mult8x8 equivalent)
        raw_product: unsigned 16-bit product from the (approximated) multiplier
        Returns corrected_product (unsigned 16-bit), and updates internal state
        if hist_update_en is True (mirrors clocked always-block ordering: the
        correction uses PRE-update state, then state updates for next cycle).
        """
        e0, e1, e2 = self.error_hist
        w0, w1, w2 = self.w

        # --- Prediction using CURRENT (pre-update) weights/history ---
        x0 = s16(e0) >> 4  # >>> 4 scaling as in RTL (arithmetic shift)
        x1 = s16(e1) >> 4
        x2 = s16(e2) >> 4
        # emulate Verilog >>> on negative numbers (arithmetic shift) via Python's
        # native >> which is already arithmetic for negative ints
        p0 = w0 * x0
        p1 = w1 * x1
        p2 = w2 * x2
        sum_full = (p0 + p1 + p2) >> WSHIFT
        pred_error = max(-32768, min(32767, sum_full))

        sum_ext = raw_product + pred_error
        if sum_ext > 0xFFFF:
            corrected = 0xFFFF
        elif sum_ext < 0:
            corrected = 0
        else:
            corrected = sum_ext & 0xFFFF

        # --- State update for NEXT cycle (uses actual_error = golden - corrected,
        #     matching how your testbench feeds actual_error back) ---
        if hist_update_en:
            expected = a8 * w8  # golden unsigned product
            actual_error = s16((expected - corrected) & 0xFFFF)

            adaptive_step = actual_error >> ERROR_SCALE  # arithmetic shift

            e_sign = self._sign_bit(actual_error & 0xFFFF)
            x0_sign = self._sign_bit(e0 & 0xFFFF)
            x1_sign = self._sign_bit(e1 & 0xFFFF)

            w0_next = w0 - (s16(w0) >> LEAK_SHIFT) + adaptive_step
            w1_next = w1 - (s16(w1) >> LEAK_SHIFT) + (-adaptive_step if x0_sign else adaptive_step)
            w2_next = w2 - (s16(w2) >> LEAK_SHIFT) + (-adaptive_step if x1_sign else adaptive_step)

            w0_next = max(self.MIN_W, min(self.MAX_W, w0_next))
            w1_next = max(self.MIN_W, min(self.MAX_W, w1_next))
            w2_next = max(self.MIN_W, min(self.MAX_W, w2_next))

            self.w = [w0_next, w1_next, w2_next]
            self.error_hist = [actual_error, e0, e1]  # shift: hist2<-hist1<-hist0<-new

        return corrected


def validate_against_rtl(rtl_trace_csv):
    """
    Compare this model's outputs against a CSV dump of your actual cocotb
    testbench run: columns a,w,raw_product,actual_error_fed,corrected_product
    (add a csv-dump line to your existing samac_all_modes_test loop to produce
    this file, then run this function before trusting the model for anything).
    """
    import csv
    model = ErrorRecoveryModel()
    mismatches = 0
    total = 0
    with open(rtl_trace_csv) as f:
        reader = csv.DictReader(f)
        for row in reader:
            a8, w8 = int(row['a']), int(row['w'])
            raw = int(row['raw_product'])
            rtl_corrected = int(row['corrected_product'])
            model_corrected = model.step(a8, w8, raw, hist_update_en=True)
            total += 1
            if model_corrected != rtl_corrected:
                mismatches += 1
                if mismatches <= 10:
                    print(f"MISMATCH at row {total}: RTL={rtl_corrected} model={model_corrected}")
    print(f"{mismatches}/{total} mismatches")
    return mismatches == 0
