`timescale 1ns/1ps

module error_recovery #(
    parameter WIDTH = 16,
    parameter WSHIFT = 8,        // Weight fixed-point fractional bits (Q8.8)
    parameter LEAK_SHIFT = 8,    // Leaky tracking stabilization
    parameter ERROR_SCALE = 6    // Damps down step scale (2^-9 = 1/512 tracking gain)
)(
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire [WIDTH-1:0]     approx_product,   
    input  wire [WIDTH-1:0]     actual_error,     
    input  wire [2:0]           precision_mode,
    input  wire                 hist_update_en,

    output reg  [WIDTH-1:0]     corrected_product,
    output wire signed [WIDTH-1:0] predicted_error,
    output wire [7:0]           error_mag
);

    wire use_exact_bypass = (precision_mode == 3'b111);

    //=========================================================================
    // Error History (3-Tap Delay Line) — signed
    //=========================================================================
    reg signed [WIDTH-1:0] error_hist_0, error_hist_1, error_hist_2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            error_hist_0 <= 16'sh0000;
            error_hist_1 <= 16'sh0000;
            error_hist_2 <= 16'sh0000;
        end else if (hist_update_en) begin
            error_hist_2 <= error_hist_1;
            error_hist_1 <= error_hist_0;
            error_hist_0 <= $signed(actual_error);
        end
    end

    //=========================================================================
    // Adaptive Weights — Attenuated Magnitude LMS Engine
    //=========================================================================
    reg signed [WIDTH-1:0] w0, w1, w2;

    wire x0_sign = error_hist_0[WIDTH-1];
    wire x1_sign = error_hist_1[WIDTH-1];
    wire x2_sign = error_hist_2[WIDTH-1];

    // FIX 2: Restrict the weight rails to max +/- 1.0 magnitude in Q8.8 space
    // 1 <<< WSHIFT = 256. This guarantees the filter scales down prediction noise.
    wire signed [WIDTH-1:0] MAX_WEIGHT = (16'sh0001 <<< WSHIFT);
    wire signed [WIDTH-1:0] MIN_WEIGHT = -(16'sh0001 <<< WSHIFT);

    // FIX 1: Attenuate the gradient step size to prevent single-cycle weight blowouts
    wire signed [WIDTH-1:0] adaptive_step = $signed(actual_error) >>> ERROR_SCALE;

    reg signed [WIDTH-1:0] w0_next, w1_next, w2_next;

    always @(*) begin
        w0_next = w0 - ($signed(w0) >>> LEAK_SHIFT) + adaptive_step; 
        w1_next = w1 - ($signed(w1) >>> LEAK_SHIFT) + (x0_sign ? -adaptive_step : adaptive_step); 
        w2_next = w2 - ($signed(w2) >>> LEAK_SHIFT) + (x1_sign ? -adaptive_step : adaptive_step); 
        
        // Tight boundary saturation constraints
        if (w0_next > MAX_WEIGHT) w0_next = MAX_WEIGHT;
        else if (w0_next < MIN_WEIGHT) w0_next = MIN_WEIGHT;

        if (w1_next > MAX_WEIGHT) w1_next = MAX_WEIGHT;
        else if (w1_next < MIN_WEIGHT) w1_next = MIN_WEIGHT;

        if (w2_next > MAX_WEIGHT) w2_next = MAX_WEIGHT;
        else if (w2_next < MIN_WEIGHT) w2_next = MIN_WEIGHT;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w0 <= 16'sh0000;
            w1 <= 16'sh0000;
            w2 <= 16'sh0000;
        end else if (hist_update_en && !use_exact_bypass) begin
            w0 <= w0_next;
            w1 <= w1_next;
            w2 <= w2_next;
        end
    end

    //=========================================================================
    // Prediction Engine: Scaled Input Multiplication Optimization
    //=========================================================================
    // Scale history lines down by 4 bits to protect internal bit width channels
    wire signed [WIDTH-1:0] x0_scaled = error_hist_0 >>> 4;
    wire signed [WIDTH-1:0] x1_scaled = error_hist_1 >>> 4;
    wire signed [WIDTH-1:0] x2_scaled = error_hist_2 >>> 4;

    wire signed [31:0] p0 = $signed(w0) * $signed(x0_scaled);
    wire signed [31:0] p1 = $signed(w1) * $signed(x1_scaled);
    wire signed [31:0] p2 = $signed(w2) * $signed(x2_scaled);

    wire signed [32:0] sum_full = ($signed(p0) + $signed(p1) + $signed(p2)) >>> WSHIFT;

    wire signed [WIDTH-1:0] pred_error_sat;
    assign pred_error_sat = (sum_full > $signed({1'b0,{(WIDTH-1){1'b1}}})) ? {1'b0,{(WIDTH-1){1'b1}}} :
                             (sum_full < -$signed({1'b0,{(WIDTH-1){1'b1}}})-1) ? {1'b1,{(WIDTH-1){1'b0}}} :
                             sum_full[WIDTH-1:0];

    assign predicted_error = pred_error_sat;

    wire [WIDTH-1:0] abs_pred_error = pred_error_sat[WIDTH-1] ? (~pred_error_sat + 1'b1) : pred_error_sat;
    assign error_mag = abs_pred_error[WIDTH-1:WIDTH-8];

    //=========================================================================
    // Zero-Extended Unsigned Addition Matrix
    //=========================================================================
    wire signed [WIDTH:0] sum_ext = $signed({1'b0, approx_product}) + pred_error_sat;
    
    always @(*) begin
        if (use_exact_bypass) begin
            corrected_product = approx_product;
        end else begin
            if (sum_ext > $signed({1'b0, 16'hFFFF}))
                corrected_product = 16'hFFFF;
            else if (sum_ext < 0)
                corrected_product = 16'h0000;
            else
                corrected_product = sum_ext[WIDTH-1:0];
        end
    end

endmodule