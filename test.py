import csv
import numpy as np

WIDTH = 16
WSHIFT = 8
LEAK_SHIFT = 8
ERROR_SCALE = 6

def s16(x):
    x = x & 0xFFFF
    return x - 0x10000 if x & 0x8000 else x

class ErrorRecoveryModel:
    def __init__(self):
        self.error_hist = [0, 0, 0]      
        self.w = [0, 0, 0]               
        self.MAX_W = 1 << WSHIFT          
        self.MIN_W = -(1 << WSHIFT)

    def _sign_bit(self, v16):
        return 1 if (v16 & 0x8000) else 0

    def step(self, a8, w8, raw_product, hist_update_en=True):
        e0, e1, e2 = self.error_hist
        w0, w1, w2 = self.w

        # --- Prediction using CURRENT (pre-update) weights/history ---
        x0 = s16(e0) >> 4  
        x1 = s16(e1) >> 4
        x2 = s16(e2) >> 4
        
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

        # --- State update for NEXT cycle (mirrors Verilog RTL exactly) ---
        if hist_update_en:
            expected = a8 * w8  
            actual_error = s16((expected - corrected) & 0xFFFF)

            adaptive_step = actual_error >> ERROR_SCALE  

            x0_sign = self._sign_bit(e0 & 0xFFFF)
            x1_sign = self._sign_bit(e1 & 0xFFFF)

            w0_next = w0 - (s16(w0) >> LEAK_SHIFT) + adaptive_step
            w1_next = w1 - (s16(w1) >> LEAK_SHIFT) + (-adaptive_step if x0_sign else adaptive_step)
            w2_next = w2 - (s16(w2) >> LEAK_SHIFT) + (-adaptive_step if x1_sign else adaptive_step)

            w0_next = max(self.MIN_W, min(self.MAX_W, w0_next))
            w1_next = max(self.MIN_W, min(self.MAX_W, w1_next))
            w2_next = max(self.MIN_W, min(self.MAX_W, w2_next))

            self.w = [w0_next, w1_next, w2_next]
            self.error_hist = [actual_error, e0, e1]

        return corrected

def validate_internal_state_against_rtl(rtl_trace_csv):
    model = ErrorRecoveryModel()
    mismatches = 0
    total = 0
    
    with open(rtl_trace_csv) as f:
        reader = csv.DictReader(f)
        for row in reader:
            a8, w8 = int(row['a']), int(row['w'])
            raw = int(row['raw_product'])
            rtl_corrected = int(row['corrected_product'])
            rtl_update_en = int(row['hist_update_en']) == 1
            
            rtl_w0 = s16(int(row['rtl_w0']))
            rtl_w1 = s16(int(row['rtl_w1']))
            rtl_w2 = s16(int(row['rtl_w2']))
            
            model_corrected = model.step(a8, w8, raw, hist_update_en=rtl_update_en)
            total += 1
            
            output_match = (model_corrected == rtl_corrected)
            weight_match = (model.w[0] == rtl_w0 and model.w[1] == rtl_w1 and model.w[2] == rtl_w2)
            
            if not (output_match and weight_match):
                mismatches += 1
                if mismatches <= 5:
                    print(f"MISMATCH at row {total}:")
                    print(f"  Output -> RTL: {rtl_corrected}, Model: {model_corrected}")
                    print(f"  Weights -> RTL: [{rtl_w0}, {rtl_w1}, {rtl_w2}], Model: {model.w}")
                    
    print(f"Internal State Verification: {mismatches}/{total} mismatches")
    return mismatches == 0

if __name__ == "__main__":
    validate_internal_state_against_rtl("rtl_trace.csv")