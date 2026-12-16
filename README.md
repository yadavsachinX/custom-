# SAMAC · Approximate multiplication and error recovery

[MAC RTL](samac_top.v) · [8×8 multiplier](approx_multi_8x8.v) · [LMS recovery](error_recovery.v) · [Cocotb tests](samac_testbench.py)

How much error does a multiplier introduce as you increase the approximation setting? The answer depends on the operands. At setting 4, the archived sweep shows roughly twice the mean error on uniform random inputs as on the FIR workload.

## Mean error distance

Each entry averages the absolute difference from the reference product over 250,000 samples. Lower values indicate closer agreement.

| Approximation setting | Uniform random | FIR workload |
| ---: | ---: | ---: |
| 0 | 0.00 | 0.00 |
| 1 | 158.50 | 88.06 |
| 2 | 404.10 | 154.62 |
| 3 | 892.46 | 618.39 |
| 4 | 1863.93 | 874.46 |
| 5 | 3708.98 | 1784.81 |
| 6 | 7036.73 | 4170.24 |
| 7 | 12161.53 | 7124.23 |

[Archived sweep data](samac_mult_sweep_results.json) includes RMSE and normalized error metrics. The table describes that saved run. The recovery tests below exercise a separate simulation path.

## Inside the datapath

- **Multiplication** — The 8×8 core selects the exact product when both approximation controls are zero. Other settings use the approximate partial-product network.
- **Recovery** — The adaptive filter uses recent errors to predict a correction. Mode `111` passes the raw product through and freezes the history registers. The multiplier controls independently select exact arithmetic.
- **Accumulation** — [samac_top.v](samac_top.v) integrates the datapath with sparsity and precision controls. The [simulation wrapper](samac_combinational_tb.v) isolates multiplication and recovery.

## Run the bypass check

Use Linux or WSL with Python, GNU Make and Icarus Verilog. From the repository root run

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install 'cocotb>=2,<3' numpy
make COCOTB_TEST_FILTER=samac_bypass_coverage_test
```

The test loads a known error, switches recovery to bypass, checks that history holds and the product passes through, then verifies that updates resume.

Run `make` in a scratch checkout for the complete suite. The sweep writes a CSV trace and the extraction tests overwrite raw and corrected NumPy lookup tables.
