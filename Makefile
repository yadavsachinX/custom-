# Makefile for Cocotb execution
SIM ?= icarus
TOPLEVEL_LANG = verilog

# Ensure ONLY the core behavioral models and your test modules are compiled
VERILOG_SOURCES = $(CURDIR)/samac_top.v \
                  $(CURDIR)/approx_multi_8x8.v \
                  $(CURDIR)/sparcity.v \
                  $(CURDIR)/precision_selector.v \
                  $(CURDIR)/leading_zero_detector.v \
                  $(CURDIR)/error_recovery.v \
		  $(CURDIR)/a.v \
		  $(CURDIR)/samac_combinational_tb.v
# Set top-level block under test
COCOTB_TOPLEVEL = samac_combinational_tb
COCOTB_TEST_MODULES = samac_testbench

include $(shell cocotb-config --makefiles)/Makefile.sim
