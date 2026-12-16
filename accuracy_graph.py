import matplotlib.pyplot as plt

# Your exact final data
bits = [1, 2, 3, 4, 5]
accuracy = [61.92, 61.29, 70.67, 67.89, 60.83]
amp_only = [61.86, 60.83, 56.42, 62.06, 59.12]

# IEEE Formatting parameters (serif font, standard academic sizes)
plt.rcParams.update({'font.size': 12, 'font.family': 'serif'})
plt.figure(figsize=(8, 5))

# 1. Zero-Knowledge Baseline (Neutral, dashed, horizontal reference)
plt.axhline(y=50, color='gray', linestyle=':', linewidth=2, label='Zero-Knowledge Baseline (50%)')

# 2. Main Data Lines (Grayscale safe: distinct markers and line styles)
plt.plot(bits, accuracy, color='black', marker='o', linestyle='-',
         linewidth=2, markersize=8, label='Full-Feature Accuracy')
plt.plot(bits, amp_only, color='black', marker='s', linestyle='--',
         linewidth=2, markersize=8, label='Amplitude-Only Baseline')

# 3. Axis Labels (No main title, managed by LaTeX/Word captions)
plt.xlabel('Approximation Severity (Bits)', fontsize=12, fontweight='bold')
plt.ylabel('Classification Accuracy (%)', fontsize=12, fontweight='bold')

# 4. Ticks and Scaling (Locking X to integer bits, focusing Y on the data spread)
plt.xticks(bits)
# FIX: Increased Y-axis upper limit to 80 to prevent legend overlap
plt.ylim(45, 80)

# 5. Clean Grid and Legend Placement
plt.grid(axis='y', linestyle='--', alpha=0.5)
plt.legend(loc='upper left', frameon=True, edgecolor='black')

# Export as a high-resolution (300 DPI) image suitable for IEEE print
plt.tight_layout()
plt.savefig('ieee_security_graph.png', dpi=300, bbox_inches='tight')
print("Graph successfully saved as 'ieee_security_graph.png'")