# SAMAC · Approximate multiplication and error recovery

[MAC RTL](samac_top.v) · [8×8 multiplier](approx_multi_8x8.v) · [LMS recovery](error_recovery.v) · [Cocotb tests](samac_testbench.py)

How much error does a multiplier introduce as you increase the approximation setting? The answer depends on the operands. At setting 4, the archived sweep shows roughly twice the mean error on uniform random inputs as on the FIR workload.

## [Run the MAC error notebook](notebooks/samac.ipynb)

The notebook checks all 65,536 unsigned operand pairs per setting using the raw and corrected NumPy tables in the repository root. It also compares 2,048 seeded dot products of length 32 using wide integer accumulation. This is a software model with fixed lookup tables. Pipeline behavior, saturation, online learning and zero skipping require separate RTL tests.

At setting 4, correction lowered exhaustive mean error distance from **1,864.25 to 1,450.22**. It improved 61,737 pairs and worsened 3,799. At settings 1–5, each corrected table returned nonzero values for all 511 pairs containing a zero. The [MAC](samac_top.v) handles skipped operations separately.

From a fresh checkout, run these commands in a Python environment at the repository root.

```bash
python -m pip install jupyterlab numpy matplotlib
python -m jupyterlab notebooks/samac.ipynb
```

## AdaPT and CNN inference

The optional [AdaPT dependency](https://github.com/dimdano/adapt/tree/f0ffc2c20684eae7c063410d608c9846d806041e) provides PyTorch kernels for approximate arithmetic. In a fresh checkout, fetch the pinned revision and check the submodule status.

```bash
git submodule update --init -- adapt
git submodule status -- adapt
```

The expected commit starts with `f0ffc2c`. AdaPT’s [LUT conversion notebook](https://github.com/dimdano/adapt/blob/f0ffc2c20684eae7c063410d608c9846d806041e/tools/LUT_convert.ipynb) generates C headers for custom multipliers. Check the signed operand mapping before using the unsigned tables from this repository.

The original CNN evaluation notebook, trained checkpoint reference, preprocessing settings and custom kernel changes are still needed to reproduce the inference experiment. The [classification plot](accuracy_graph.py) compares full-feature and amplitude-only classifiers in a separate [signal distinguishability experiment](security_distinguishability_experiment.py). Its percentages measure a different task from CNN inference.

## Archived workload results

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

Run `make` to exercise the multiplier and recovery wrapper. The sweep writes `rtl_trace.csv`. Extraction tests save regenerated lookup tables under `sim_build/luts/` by default. Set `SAMAC_LUT_DIR` to choose another output directory.

The [full MAC testbench](tb_samac_top.v) targets a separate design, including its accumulator and skip controls.
