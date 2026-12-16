import subprocess
import re
import os

modes = [0, 1, 2, 3, 4, 5, 6, 7]
yosys_path = "/home/sachin/Utils/oss-cad-suite/bin/yosys"

print("=========================================================")
print("   RUNNING FIXED-MODE ARCHITECTURAL AREA SWEEP")
print("=========================================================\n")
print(f"{'Mode':<10} | {'Total Isolated Gates':<20}")
print("-" * 40)

try:
    for mode in modes:
        # Define the macro string for the specific mode (e.g., 3'b000)
        macro_flag = f"-D SYNTH_MODE_FORCE=3'b{mode:03b}"
        
        # Write out the Yosys script passing the macro to the compiler front-end
        ys_script = f"""
read_verilog {macro_flag} -sv approx_multi_8x8.v error_recovery.v leading_zero_detector.v mixed_precision_multi.v precision_selector.v samac_top.v sparcity.v
hierarchy -top samac_top
proc; opt; fsm; opt; memory; opt; techmap; opt
abc -fast
stat
"""
        with open("run_synth.ys", "w") as f:
            f.write(ys_script)
            
        # Execute the Yosys synthesis pass
        result = subprocess.run(
            [yosys_path, "-s", "run_synth.ys"], 
            text=True, 
            stdout=subprocess.PIPE, 
            stderr=subprocess.PIPE
        )
        
        # Sum up all cell primitives mapped by Yosys
        valid_counts = []
        for line in result.stdout.split('\n'):
            match = re.search(r"^\s+(\d+)\s+([\$\w\\]+)", line)
            if match:
                count, name = match.group(1), match.group(2)
                if "submodules" not in name:
                    valid_counts.append(int(count))
        
        cell_count = sum(valid_counts) if valid_counts else None
            
        if cell_count:
            print(f"Mode {mode:<5} | {cell_count:<20}")
        else:
            print(f"Mode {mode:<5} | N/A  --> [COMPILE ERROR]")
            break

finally:
    # Clean up the script runner artifact cleanly
    if os.path.exists("run_synth.ys"):
        os.remove("run_synth.ys")