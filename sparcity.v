module sparsity_detector #(
    parameter WIDTH = 16
)(
    input  wire [WIDTH-1:0] activation,
    input  wire [WIDTH-1:0] weight,
    output wire             skip
);

    // Detect whether activation or weight is zero
    wire act_zero    = ~|activation;   // 1 if activation == 0
    wire weight_zero = ~|weight;       // 1 if weight == 0

    // Skip multiplication whenever either operand is zero.
    // This also covers the case where both operands are zero,
    // since 0 × X = 0 and 0 × 0 = 0.
    assign skip = act_zero | weight_zero;

endmodule