import numpy as np

raw1 = np.load('lut_raw_bits1.npy').astype(np.int64)
corr1 = np.load('lut_corrected_bits1.npy').astype(np.int64)

# Golden multiplication table
golden = np.zeros((256, 256), dtype=np.int64)

for a in range(256):
    for w in range(256):
        golden[a, w] = a * w

err_raw = np.abs(golden - raw1)
err_corr = np.abs(golden - corr1)

print("Raw MED:", err_raw.mean())
print("Corrected MED:", err_corr.mean())
print("Corrected WORSE than raw at N pairs:", np.sum(err_corr > err_raw), "/65536")
print("Corrected BETTER than raw at N pairs:", np.sum(err_corr < err_raw), "/65536")
diff_raw = golden - raw1
diff_corr = golden - corr1

print("Raw MaxAbsErr:", np.abs(diff_raw).max())
print("Corrected MaxAbsErr:", np.abs(diff_corr).max())

print("Raw error std:", diff_raw.std())
print("Corrected error std:", diff_corr.std())

# Is corrected error systematically biased in one direction (not centered at 0)?
print("Raw mean signed error:", diff_raw.mean())
print("Corrected mean signed error:", diff_corr.mean())

# Where SAMAC is worse, how much worse? Check the worst offenders specifically.
worse_mask = np.abs(diff_corr) > np.abs(diff_raw)
print("Among worse pairs, avg raw err:", np.abs(diff_raw)[worse_mask].mean())
print("Among worse pairs, avg corr err:", np.abs(diff_corr)[worse_mask].mean())
print("Among worse pairs, max corr err:", np.abs(diff_corr)[worse_mask].max())
