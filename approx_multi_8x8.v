module approx_mult8x8 (
    input  wire [7:0]  a,               // activation low byte
    input  wire [7:0]  w,               // weight low byte
    input  wire [3:0]  a_approx_bits,   // 0, 4, or 8
    input  wire [3:0]  w_approx_bits,   // 0, 4, or 8
    input  wire        aggressive,      // Left for interface compatibility
    output wire [15:0] product
);
    localparam PW = 18; // internal row width

    // ------------------------------------------------------------------
    // Exact mode: true only when BOTH operands are fully unapproximated.
    // In this case the compressor tree below is bypassed entirely, since
    // it cannot represent count=4 without a 3rd output bit (see
    // approx_3to2_compressor). Rather than restructure the shared tree
    // to propagate a cout at weight x4 through two compression stages
    // (which would require 6 streams into stage 2, not 4, changing the
    // whole topology), we compute a separate, independently-correct
    // exact product and mux it in. This keeps the approximate datapath
    // (and its previously-characterized PPA numbers) completely
    // untouched.
    // ------------------------------------------------------------------
    wire exact_mode = (a_approx_bits == 4'd0) && (w_approx_bits == 4'd0);

    // ------------------------------------------------------------------
    // Partial product bit generation (Truncation technique)
    // ------------------------------------------------------------------
    wire [7:0] pp [0:7];
    genvar j, k;
    generate
        for (j = 0; j < 8; j = j + 1) begin : gen_row
            for (k = 0; k < 8; k = k + 1) begin : gen_col
                wire approx_here = (j < w_approx_bits) || (k < a_approx_bits);
                assign pp[j][k] = approx_here ? 1'b0 : (w[j] & a[k]);
            end
        end
    endgenerate
    wire [PW-1:0] row [0:7];
    generate
        for (j = 0; j < 8; j = j + 1) begin : gen_shift
            assign row[j] = ({{(PW-8){1'b0}}, pp[j]}) << j;
        end
    endgenerate

    // ------------------------------------------------------------------
    // Stage 1 Compression (4 rows -> 2 rows, twice: 8->4->2)
    // Unchanged approximate path. exact_mode tied to 0 here always --
    // this tree is never asked to be exact; when exact_mode=1 its
    // output is simply not selected at the final mux.
    // ------------------------------------------------------------------
    wire [PW-1:0] sumA, carryA_shifted;
    genvar p;
    generate
        for (p = 0; p < PW; p = p + 1) begin : gen_stage1_groupA
            wire s_bit, c_bit;
            approx_3to2_compressor u_cmpA (
                .in({row[3][p], row[2][p], row[1][p], row[0][p]}),
                .sum(s_bit),
                .carry(c_bit),
                .reordered_out()
            );
            assign sumA[p] = s_bit;
            if (p < PW-1)
                assign carryA_shifted[p+1] = c_bit;
        end
        assign carryA_shifted[0] = 1'b0;
    endgenerate

    wire [PW-1:0] sumB, carryB_shifted;
    generate
        for (p = 0; p < PW; p = p + 1) begin : gen_stage1_groupB
            wire s_bit, c_bit;
            approx_3to2_compressor u_cmpB (
                .in({row[7][p], row[6][p], row[5][p], row[4][p]}),
                .sum(s_bit),
                .carry(c_bit),
                .reordered_out()
            );
            assign sumB[p] = s_bit;
            if (p < PW-1)
                assign carryB_shifted[p+1] = c_bit;
        end
        assign carryB_shifted[0] = 1'b0;
    endgenerate

    // ------------------------------------------------------------------
    // Stage 2 Compression ({sumA, carryA_shifted, sumB, carryB_shifted} -> 2 rows)
    // ------------------------------------------------------------------
    wire [PW-1:0] sum2, carry2_shifted;
    generate
        for (p = 0; p < PW; p = p + 1) begin : gen_stage2
            wire s_bit, c_bit;
            approx_3to2_compressor u_cmp2 (
                .in({carryB_shifted[p], sumB[p], carryA_shifted[p], sumA[p]}),
                .sum(s_bit),
                .carry(c_bit),
                .reordered_out()
            );
            assign sum2[p] = s_bit;
            if (p < PW-1)
                assign carry2_shifted[p+1] = c_bit;
        end
        assign carry2_shifted[0] = 1'b0;
    endgenerate

    // Approximate-path combine (unchanged, uses ORIGINAL unmodified
    // approx_3to2_compressor -- no exact_mode/cout needed anywhere in
    // this module, since exact mode is handled entirely by the
    // separate path below)
    wire [PW-1:0] approx_final_sum;
    assign approx_final_sum = sum2 + carry2_shifted;

    // ------------------------------------------------------------------
    // Exact path: independent, straightforward reduction of the 8
    // partial product rows. When exact_mode=1, a_approx_bits and
    // w_approx_bits are both 0, so `row[]` already holds the true,
    // untruncated Booth/AND partial products -- this is a correct,
    // ordinary 8x8 unsigned multiply of those same rows.
    // ------------------------------------------------------------------
    wire [PW-1:0] exact_final_sum;
    assign exact_final_sum = row[0] + row[1] + row[2] + row[3]
                            + row[4] + row[5] + row[6] + row[7];

    // ------------------------------------------------------------------
    // Final output mux
    // ------------------------------------------------------------------
    assign product = exact_mode ? exact_final_sum[15:0] : approx_final_sum[15:0];

endmodule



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
