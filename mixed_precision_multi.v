`timescale 1ns/1ps

module mixed_precision_mult #(
    parameter WIDTH = 16
)(
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire [WIDTH-1:0]       activation,
    input  wire [WIDTH-1:0]       weight,
    input  wire [2:0]             precision_mode,
    output reg  [2*WIDTH-1:0]     product,
    output wire [2*WIDTH-1:0]     actual_error
);

    //------------------------------------------------------------
    // Width guard (elaboration-time)
    //------------------------------------------------------------
    generate
        if (WIDTH % 2 != 0) begin : g_width_check
            initial $fatal(1, "mixed_precision_mult: WIDTH (%0d) must be even", WIDTH);
        end
    endgenerate

    //------------------------------------------------------------
    // Mode decode (With Macro Override for Isolated Synthesis Sweep)
    //------------------------------------------------------------
    `ifdef SYNTH_MODE_FORCE
        wire [2:0] active_mode = `SYNTH_MODE_FORCE;
    `else
        wire [2:0] active_mode = precision_mode;
    `endif

    wire w_exact    = active_mode[2];
    wire a_exact    = active_mode[1];
    wire aggressive = active_mode[0];
    
    wire [3:0] w_approx_bits = w_exact ? 4'd0 : (aggressive ? 4'd6 : 4'd4);
    wire [3:0] a_approx_bits = a_exact ? 4'd0 : (aggressive ? 4'd6 : 4'd4);

    //------------------------------------------------------------
    // Exact reference (SIGNED two's-complement)
    //------------------------------------------------------------
    wire signed [WIDTH-1:0]   s_activation = activation;
    wire signed [WIDTH-1:0]   s_weight     = weight;
    wire signed [2*WIDTH-1:0] exact_product_s = s_activation * s_weight;
    wire [2*WIDTH-1:0] exact_product;
    assign exact_product = exact_product_s;

    //------------------------------------------------------------
    // Quadrant decomposition
    //------------------------------------------------------------
    localparam HALF = WIDTH/2;
    wire [HALF-1:0] a_h = activation[WIDTH-1:HALF];
    wire [HALF-1:0] a_l = activation[HALF-1:0];
    wire [HALF-1:0] w_h = weight[WIDTH-1:HALF];
    wire [HALF-1:0] w_l = weight[HALF-1:0];

    // HH: signed x signed
    wire signed [HALF-1:0]   s_ah = a_h;
    wire signed [HALF-1:0]   s_wh = w_h;
    wire signed [2*HALF-1:0] hh_s = s_ah * s_wh;

    // MID: signed x unsigned (zero-extend the unsigned operand by 1 bit)
    wire signed [HALF:0]      s_al_u = {1'b0, a_l};
    wire signed [HALF:0]      s_wl_u = {1'b0, w_l};
    wire signed [2*HALF:0]    mid_t1 = s_ah * s_wl_u;   // a_h * w_l
    wire signed [2*HALF:0]    mid_t2 = s_wh * s_al_u;   // a_l * w_h
    wire signed [2*HALF+1:0]  mid_s  = mid_t1 + mid_t2; 

    // LL: unsigned x unsigned
    wire [2*HALF-1:0] ll_exact;
    assign ll_exact = a_l * w_l;
    
    wire [2*HALF-1:0] ll_approx;
    approx_mult8x8 u_ll_approx(
        .a(a_l),
        .w(w_l),
        .a_approx_bits(a_approx_bits),
        .w_approx_bits(w_approx_bits),
        .aggressive(aggressive),
        .product(ll_approx)
    );
    
    wire use_exact_ll = w_exact && a_exact;
    wire [2*HALF-1:0] ll = use_exact_ll ? ll_exact : ll_approx;

    //------------------------------------------------------------
    // Final assembly: explicit signed sign-extension and shifting
    //------------------------------------------------------------
    wire signed [2*WIDTH-1:0] hh_full =
        ($signed({{WIDTH{hh_s[2*HALF-1]}}, hh_s})) << WIDTH;

    wire signed [2*WIDTH-1:0] mid_full =
        ($signed({{(2*WIDTH-(2*HALF+2)){mid_s[2*HALF+1]}}, mid_s})) << HALF;

    wire signed [2*WIDTH-1:0] ll_full =
        $signed({{(2*WIDTH-2*HALF){1'b0}}, ll});

    wire signed [2*WIDTH-1:0] approx_product_s = hh_full + mid_full + ll_full;
    wire [2*WIDTH-1:0] approx_product;
    assign approx_product = approx_product_s;

    //------------------------------------------------------------
    // Pipeline registers (Aligned & Fixed Widths)
    //------------------------------------------------------------
    reg [2*WIDTH-1:0] exact_product_r;
    reg [2*WIDTH-1:0] actual_error_r;

    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            product         <= 0;
            exact_product_r <= 0;
            actual_error_r  <= 0;
        end
        else begin
            product         <= approx_product;
            exact_product_r <= exact_product;
            // Aligned: Both exact_product and approx_product are from the current combinational cycle
            actual_error_r  <= exact_product - approx_product;
        end
    end

    // actual_error matches the pipeline stage of 'product'
    assign actual_error = actual_error_r;

endmodule