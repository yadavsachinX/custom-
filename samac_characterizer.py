import numpy as np

def run_characterization(num_samples=10_000_000):
    print(f"Generating {num_samples:,} random 16-bit input samples...")
    
    # Generate high-density uniform signed 16-bit integers (-32768 to 32767)
    # This guarantees exhaustive coverage that standard testbenches miss
    a = np.random.randint(-32768, 32768, size=num_samples, dtype=np.int32)
    w = np.random.randint(-32768, 32768, size=num_samples, dtype=np.int32)
    
    # ----------------------------------------------------------------
    # 1. GOLDEN REFERENCE PATH (Exact IEEE Signed Multiplication)
    # ----------------------------------------------------------------
    # Handle sparsity bypass mapping: if either is 0, product is 0
    exact_prod = np.where((a == 0) | (w == 0), 0, a * w)
    
    print("\n=========================================================")
    print("      APPROXIMATE COMPUTING ERROR METRICS (PYTHON)")
    print("=========================================================")
    
    # ----------------------------------------------------------------
    # 2. APPROXIMATE LOGIC PATHS (Map your RTL logic here)
    # ----------------------------------------------------------------
    # Example Mode A: Truncate lower 4 bits of multipliers
    # (Emulates dropping columns in a partial product matrix)
    a_mode_a = a & ~0xF
    w_mode_a = w & ~0xF
    approx_prod_a = np.where((a == 0) | (w == 0), 0, a_mode_a * w_mode_a)
    calculate_metrics("Mode A (Truncate 4-LSBs)", exact_prod, approx_prod_a)
    
    # Example Mode B: Truncate lower 8 bits of multipliers
    a_mode_b = a & ~0xFF
    w_mode_b = w & ~0xFF
    approx_prod_b = np.where((a == 0) | (w == 0), 0, a_mode_b * w_mode_b)
    calculate_metrics("Mode B (Truncate 8-LSBs)", exact_prod, approx_prod_b)

def calculate_metrics(mode_name, golden, approx):
    # Calculate absolute error distance: |Exact - Approx|
    error_distance = np.abs(golden - approx)
    
    # Mean Error Distance (MED)
    med = np.mean(error_distance)
    
    # Normalized MED (NMED) - scaled by max possible 32-bit output amplitude (2^31 - 1)
    nmed = med / (2**31 - 1)
    
    # Mean Relative Error Distance (MRED)
    # Bypasses divisions by zero where golden product is zero
    valid_mask = golden != 0
    if np.any(valid_mask):
        mred = np.mean(error_distance[valid_mask] / np.abs(golden[valid_mask])) * 100.0
    else:
        mred = 0.0
        
    # Root Mean Square Error Distance (RMS-ED)
    rmse = np.sqrt(np.mean(error_distance**2))
    
    print(f"{mode_name}:")
    print(f"  -> MED    = {med:.4f}")
    print(f"  -> NMED   = {nmed:.8f}")
    print(f"  -> MRED   = {mred:.4f}%")
    print(f"  -> RMS-ED = {rmse:.4f}\n")

if __name__ == "__main__":
    run_characterization()