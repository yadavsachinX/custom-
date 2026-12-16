# Makefile for Cocotb execution
SIM ?= icarus
TOPLEVEL_LANG = verilog

# Ensure ONLY the core behavioral models and your test modules are compiled
VERILOG_SOURCES = $(PWD)/samac_top.v \
                  $(PWD)/approx_multi_8x8.v \
                  $(PWD)/sparcity.v \
                  $(PWD)/precision_selector.v \
                  $(PWD)/leading_zero_detector.v \
                  $(PWD)/error_recovery.v \
		  $(PWD)/a.v \
		  $(PWD)/samac_combinational_tb.v
# Set top-level block under test
TOPLEVEL = samac_combinational_tb
MODULE = samac_testbench

# Overriding compile-time parameters directly at compilation time (e.g., locked to pure exact baseline)
EXTRA_ARGS += -P approx_mult8x8.APPROX_BITS_A=0 -P approx_mult8x8.APPROX_BITS_W=0

include $(shell cocotb-config --makefiles)/Makefile.sim
