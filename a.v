//////////////////////////////////////////////////////////////////////////////
// Module: approx_3to2_compressor
// Description: Approximate compressor with input reordering (count-based).
//              4 inputs (A,B,C,D) compressed to {carry, sum}.
//              Exact for count = 0..3; saturates (intentional, minimal
//              error) for count = 4, since 2 output bits can only encode
//              0..3.
//
// Fix log:
//   - carry was incorrectly driven by Y2 (count>=3). Correct expression
//     is Y1 (count>=2), otherwise count=2 produced carry=0,sum=0 (value 0)
//     instead of the correct value 2 -- a large, non-intentional error.
//   - Removed dead half-adder/full-adder counting logic (ha1_*, ha2_*,
//     fa_*) that was computed but never connected to anything; `count`
//     is computed directly via bit-sum, which is correct and simpler.
//////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
module approx_3to2_compressor (
    input  wire [3:0] in,      // A, B, C, D
    output wire       sum,
    output wire       carry,
    output wire [3:0] reordered_out  // For debugging
);

    //=========================================================================
    // Stage 1: Count number of 1s in input
    //=========================================================================
    wire [2:0] count;
    assign count = in[0] + in[1] + in[2] + in[3];

    //=========================================================================
    // Stage 2: Map count to reordered (thermometer-coded) pattern Y3Y2Y1Y0
    //=========================================================================
    reg [3:0] reordered;

    always @(*) begin
        case (count)
            3'd0: reordered = 4'b0000;  // 0 ones
            3'd1: reordered = 4'b0001;  // 1 one
            3'd2: reordered = 4'b0011;  // 2 ones
            3'd3: reordered = 4'b0111;  // 3 ones
            3'd4: reordered = 4'b1111;  // 4 ones
            default: reordered = 4'b0000;
        endcase
    end

    assign reordered_out = reordered;

    //=========================================================================
    // Stage 3: Approximate Compressor Logic
    //=========================================================================
    wire Y3 = reordered[3];
    wire Y2 = reordered[2];
    wire Y1 = reordered[1];
    wire Y0 = reordered[0];

    // carry = 1 whenever count >= 2  (i.e. Y1), NOT Y2 (count >= 3).
    // Using Y2 here was the bug: it made count=2 collapse to {0,0}
    // instead of the correct {1,0}.
    assign carry = Y1;
    // sum: 1 for count in {1,3,4}, 0 for count in {0,2}. Verified correct
    // against the truth table (unchanged from original).
    assign sum   = Y0 & (Y2 | ~Y1);

endmodule