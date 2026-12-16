import subprocess
import re
import os

target_modes = [7, 4, 1]
yosys_path = "/home/sachin/Utils/oss-cad-suite/bin/yosys"

print("=========================================================")
print("   SYNTHESIZING FLATTENED ARITHMETIC CORE PER MODE")
print("=========================================================\n")
print(f"{'Target Mode':<15} | {'True Mapped Silicon Gates':<25}")
print("-" * 45)

try:
    for mode in target_modes:
        # INJECTING FLATTEN PATH: This dissolves approx_mult8x8 boundaries 
        # allowing Yosys to wipe away unused logic paths into absolute nothingness.
        ys_script = f"""
read_verilog -D SYNTH_MODE_FORCE=3'b{mode:03b} -sv approx_multi_8x8.v mixed_precision_multi.v
hierarchy -top mixed_precision_mult
proc; flatten; opt; fsm; opt; memory; opt; techmap; opt
abc -fast
stat
"""
        with open("isolated_run.ys", "w") as f:
            f.write(ys_script)
            
        result = subprocess.run(
            [yosys_path, "-s", "isolated_run.ys"], 
            text=True, 
            stdout=subprocess.PIPE, 
            stderr=subprocess.PIPE
        )
        
        # Parse the true local cell count from the flattened top-level matrix block
        valid_counts = []
        for line in result.stdout.split('\n'):
            match = re.search(r"^\s+(\d+)\s+([\$\w\\]+)", line)
            if match:
                count, name = match.group(1), match.group(2)
                # Exclude scopeinfo and submodules strings safely
                if not any(x in name for x in ["submodules", "scopeinfo", "print"]):
                    valid_counts.append(int(count))
        
        cell_count = sum(valid_counts) if valid_counts else None
            
        if cell_count:
            print(f"Mode {mode:<10} | {cell_count:<25}")
        else:
            print(f"Mode {mode:<10} | N/A  --> [COMPILE ERROR]")
            break

finally:
    if os.path.exists("isolated_run.ys"):
        os.remove("isolated_run.ys")