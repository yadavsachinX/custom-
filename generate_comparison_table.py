"""
generate_comparison_table.py
Merges SAMAC's measured sweep results with literature SOTA numbers
(SPARX, arXiv:2606.09946, Table I) into one paper-ready markdown table.

Run this AFTER the cocotb sweep has produced samac_mult_sweep_results.json.
"""
import json

with open("samac_mult_sweep_results.json") as f:
    samac_results = json.load(f)

# ---------------------------------------------------------------------------
# Literature reference rows (SPARX, arXiv:2606.09946, Table I).
# Area/Power/Freq are ASIC synthesis numbers from that paper's target node --
# NOT directly comparable to SAMAC until SAMAC is synthesized on a matched
# node. Included here for context only; mark clearly in the paper caption.
# ---------------------------------------------------------------------------
LITERATURE_ROWS = [
    {"design": "Accurate (Radix-4 Booth)", "area_um2": 526, "power_mW": 58.43, "freq_MHz": 147,   "nmed_x1e3": 0.0,  "mae_pct": 0.0},
    {"design": "ROBA [18]",                "area_um2": 528, "power_mW": 38.46, "freq_MHz": 294,   "nmed_x1e3": 4.8,  "mae_pct": 2.92},
    {"design": "HRALM [20]",               "area_um2": 493, "power_mW": 17.94, "freq_MHz": 142.8, "nmed_x1e3": 7.2,  "mae_pct": 6.5},
    {"design": "AS-ROBA [18]",             "area_um2": 447, "power_mW": 18.24, "freq_MHz": 232.4, "nmed_x1e3": 12.7, "mae_pct": 3.39},
    {"design": "LOBO [19]",                "area_um2": 440, "power_mW": 18.33, "freq_MHz": 130,   "nmed_x1e3": 11.4, "mae_pct": 6.1},
    {"design": "R4ABM [15]",               "area_um2": 631, "power_mW": 34.36, "freq_MHz": 161,   "nmed_x1e3": 9.3,  "mae_pct": 2.45},
    {"design": "ALM-SOA [32]",             "area_um2": 467, "power_mW": 20.32, "freq_MHz": 266,   "nmed_x1e3": 8.5,  "mae_pct": 8.06},
    {"design": "DRUM [33]",                "area_um2": 415, "power_mW": 44.36, "freq_MHz": 294,   "nmed_x1e3": 20.2, "mae_pct": 6.7},
    {"design": "M-TRUNC [21]",             "area_um2": 387, "power_mW": 19.31, "freq_MHz": 221,   "nmed_x1e3": 23.0, "mae_pct": 14.43},
    {"design": "ILM [22]",                 "area_um2": 254, "power_mW": 10.78, "freq_MHz": 312.5, "nmed_x1e3": 10.4, "mae_pct": 11.84},
]

# Which SAMAC operating points to feature: pick the ones matching your
# named modes (soft=4-bit, aggressive=6-bit), on the uniform-random
# workload for direct comparability with the literature's typical
# benchmarking convention.
SAMAC_FEATURED = [
    ("uniform_random_bits1", "SAMAC (light, 1-bit trunc.)"),
    ("uniform_random_bits4", "SAMAC (soft-approx, 4-bit)"),
    ("uniform_random_bits6", "SAMAC (aggressive-approx, 6-bit)"),
]

def build_table():
    rows = []
    for design in LITERATURE_ROWS:
        rows.append({
            "Design": design["design"],
            "Area (um2)": design["area_um2"],
            "Power (mW)": design["power_mW"],
            "Freq (MHz)": design["freq_MHz"],
            "NMED (x1e-3)": design["nmed_x1e3"],
            "MAE / MRED (%)": design["mae_pct"],
            "Source": "literature (28nm, arXiv:2606.09946)"
        })

    for key, label in SAMAC_FEATURED:
        m = samac_results[key]
        rows.append({
            "Design": label,
            "Area (um2)": "TBD (pending synthesis)",
            "Power (mW)": "TBD (pending synthesis)",
            "Freq (MHz)": "TBD (pending synthesis)",
            "NMED (x1e-3)": round(m["NMED_x1e3"], 2),
            "MAE / MRED (%)": round(m["MRED_pct"], 2),
            "Source": f"measured, n={m['num_samples']}, {m['workload']}"
        })
    return rows

def print_markdown(rows):
    headers = ["Design", "Area (um2)", "Power (mW)", "Freq (MHz)", "NMED (x1e-3)", "MAE / MRED (%)"]
    print("| " + " | ".join(headers) + " |")
    print("|" + "|".join(["---"] * len(headers)) + "|")
    for r in rows:
        print("| " + " | ".join(str(r[h]) for h in headers) + " |")
    print()
    print("Sources:")
    for r in rows:
        print(f"  {r['Design']}: {r['Source']}")

if __name__ == "__main__":
    rows = build_table()
    print_markdown(rows)