import subprocess
import os

target_modes = [7, 4, 1]
yosys_path = "/home/sachin/Utils/oss-cad-suite/bin/yosys"

print("=========================================================")
print("   EXPORTING FLATTENED GATE-LEVEL NETLISTS FOR SIMULATION")
print("=========================================================\n")

try:
    for mode in target_modes:
        output_netlist = f"mixed_precision_mult_gate_mode{mode}.v"
        
        ys_script = f"""
read_verilog -D SYNTH_MODE_FORCE=3'b{mode:03b} -sv approx_multi_8x8.v mixed_precision_multi.v
hierarchy -top mixed_precision_mult
proc; flatten; opt; fsm; opt; memory; opt; techmap; opt
abc -fast
write_verilog {output_netlist}
"""
        with open("export_run.ys", "w") as f:
            f.write(ys_script)
            
        subprocess.run(
            [yosys_path, "-s", "export_run.ys"], 
            text=True, 
            stdout=subprocess.PIPE, 
            stderr=subprocess.PIPE
        )
        
        if os.path.exists(output_netlist):
            print(f"Mode {mode} --> Exported successfully to {output_netlist}")
        else:
            print(f"Mode {mode} --> [EXPORT FAILED]")

finally:
    if os.path.exists("export_run.ys"):
        os.remove("export_run.ys")