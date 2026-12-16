`timescale 1ns/1ps

module samac_combinational_tb (
    input  wire        clk,               // Passed up to python loop
    input  wire        rst_n,             // Passed up to python loop
    input  wire [7:0]  a,
    input  wire [7:0]  w,
    input  wire [3:0]  a_approx_bits,
    input  wire [3:0]  w_approx_bits,
    input  wire [15:0] actual_error,      // Feedback lane to update LMS history
    input  wire        hist_update_en,    // Pulse to shift history registers
    output wire [15:0] product,
    output wire [15:0] predicted_error,
    output wire [7:0]  error_mag
);

    wire [15:0] raw_product;

    // 1. Instantiate the raw approximate core multiplier
    approx_mult8x8 uut (
        .a(a),
        .w(w),
        .a_approx_bits(a_approx_bits),
        .w_approx_bits(w_approx_bits),
        .aggressive(1'b0),
        .product(raw_product)
    );

    // 2. Instantiate Error Recovery with explicit 16-bit width overrides 
    // and exact port mapping matching your RTL
    // 2. Instantiate Error Recovery with bypass permanently turned off for the sweep
    error_recovery #(
        .WIDTH(16)
    ) u_recovery (
        .clk(clk),
        .rst_n(rst_n),
        .approx_product(raw_product),
        .actual_error(actual_error),
        .precision_mode(3'b000), // Permanently tied low to force active LMS correction
        .hist_update_en(hist_update_en),
        .corrected_product(product),
        .predicted_error(predicted_error),
        .error_mag(error_mag)
    );

endmodule