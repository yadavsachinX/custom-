`timescale 1ns/1ps
module exact_mult8x8_baseline (
    input  wire [7:0]  a,
    input  wire [7:0]  w,
    output wire [15:0] product
);
    // Absolute pure unsigned multiplication matrix reference point
    assign product = a * w;
endmodule
