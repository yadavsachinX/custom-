# Makefile for Cocotb execution
SIM ?= icarus
TOPLEVEL_LANG = verilog

# Dependencies of the multiplier and recovery wrapper
VERILOG_SOURCES = $(addprefix $(CURDIR)/,a.v approx_multi_8x8.v error_recovery.v samac_combinational_tb.v)

# Set top-level block under test
COCOTB_TOPLEVEL = samac_combinational_tb
COCOTB_TEST_MODULES = samac_testbench

include $(shell cocotb-config --makefiles)/Makefile.sim
