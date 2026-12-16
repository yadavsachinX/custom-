`timescale 1ns/1ps

module samac_top #(
    parameter WIDTH = 16,               // Operand width (8, 16, 32)
    parameter ACC_WIDTH = 32,           // Accumulator width
    parameter SPARSITY_EN = 1,          // Enable sparsity detection
    parameter ERROR_RECOVERY_EN = 1     // Enable online error recovery
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // Configuration Inputs
    input  wire [2:0]              layer_config,
    input  wire                    config_valid,

    // Primary Datapath Inputs
    input  wire [WIDTH-1:0]        activation,
    input  wire [WIDTH-1:0]        weight,
    input  wire                    input_valid,

    // Accumulator Interface
    input  wire                    acc_clear,
    input  wire                    acc_load,
    input  wire [ACC_WIDTH-1:0]    acc_load_val,

    // System Outputs
    output reg  [ACC_WIDTH-1:0]    acc_out,
    output reg                     acc_out_valid,
    output wire                    skip_flag,
    output wire [2:0]              active_mode,
    output wire [7:0]              error_estimate
);
        
    //======================================================================
    // Structural Interconnect Wires
    //======================================================================
    wire                    sparsity_skip;
    wire [2*WIDTH-1:0]      mult_product;
    wire [2*WIDTH-1:0]      mult_corrected;
    wire [2*WIDTH-1:0]      error_actual;
    wire [2*WIDTH-1:0]      error_pred;

    // Balanced Control Pipeline Registers
    // FIXED: added *_pipe_1a stage. mixed_precision_mult has its own
    // internal pipeline register (product <= approx_product), adding
    // 1 cycle of latency to mult_product that was NOT previously
    // mirrored in the valid/mode/skip control chain. Without this
    // extra stage, valid_pipe_2/mode_pipe_2/skip_pipe_2 described a
    // DIFFERENT (later) input sample than the mult_product data they
    // were bundled with in the Stage 2 register block below -- a
    // permanent 1-cycle control/data misalignment that could pair a
    // valid/skip flag from one activation/weight pair with the
    // multiplier output from the previous pair.
    reg [WIDTH-1:0] act_pipe_0,    act_pipe_1;
    reg [WIDTH-1:0] weight_pipe_0, weight_pipe_1;
    reg [2:0]       mode_pipe_0,   mode_pipe_1,   mode_pipe_1a, mode_pipe_2,   mode_pipe_3,   mode_pipe_4,   mode_pipe_5;
    reg             valid_pipe_0,  valid_pipe_1,  valid_pipe_1a, valid_pipe_2,  valid_pipe_3,  valid_pipe_4;
    reg             skip_pipe_1,   skip_pipe_1a,  skip_pipe_2,   skip_pipe_3,   skip_pipe_4,   skip_pipe_5;

    // Balanced Datapath Pipeline Registers
    reg [2*WIDTH-1:0] product_pipe_2;
    reg [2*WIDTH-1:0] error_actual_pipe_2;
    reg [2*WIDTH-1:0] corrected_pipe_3;

    // Timing Optimization Pipeline Registers (Stage 3 Delayed Layer)
    reg [2*WIDTH-1:0] corrected_pipe_3_delayed;
    reg               valid_pipe_3_delayed;
    reg               skip_pipe_3_delayed;
    reg [2:0]         mode_pipe_3_delayed;
        //======================================================================
        // Manual Override (Combinational)
        //======================================================================
        
        wire        override_en   = config_valid;
        wire [2:0]  override_mode = layer_config;


    reg [ACC_WIDTH-1:0] accumulator;
    reg [ACC_WIDTH-1:0] acc_next;



    //======================================================================
    // Runtime Precision Auto-Selection
    //======================================================================
    wire [3:0] act_lz_count,    weight_lz_count;
    wire [1:0] act_magnitude,   weight_magnitude;

    leading_zero_detector #(.WIDTH(WIDTH)) u_lzd_act (
        .data(activation),
        .lz_count(act_lz_count),
        .magnitude_class(act_magnitude)
    );

    leading_zero_detector #(.WIDTH(WIDTH)) u_lzd_weight (
        .data(weight),
        .lz_count(weight_lz_count),
        .magnitude_class(weight_magnitude)
    );

    wire [2:0] precision_mode_selected;

    precision_selector u_precision_selector (
        .act_magnitude(act_magnitude),
        .weight_magnitude(weight_magnitude),
        .layer_config(override_mode),
        .config_valid(override_en),
        .precision_mode(precision_mode_selected)
    );

    //======================================================================
    // Pipeline Stage 0: Input Capture
    //======================================================================
    always @(posedge clk or negedge rst_n) begin
    
        if (!rst_n) begin
            act_pipe_0    <= {WIDTH{1'b0}};
            weight_pipe_0 <= {WIDTH{1'b0}};
            mode_pipe_0   <= 3'b111;
            valid_pipe_0  <= 1'b0;
        end else begin
            act_pipe_0    <= activation;
            weight_pipe_0 <= weight;
            
            // ==========================================================
            // MODIFIED FOR FIXED AREA SYNTHESIS SWEEP
            // ==========================================================
            `ifdef SYNTH_MODE_FORCE
                mode_pipe_0   <= `SYNTH_MODE_FORCE;
            `else
                mode_pipe_0   <= precision_mode_selected;
            `endif
            // ==========================================================

            valid_pipe_0  <= input_valid;
        end
    end

    //======================================================================
    // Pipeline Stage 1: Sparsity Analysis Block
    //======================================================================
    generate
        if (SPARSITY_EN) begin : gen_sparsity
            sparsity_detector #(.WIDTH(WIDTH)) u_sparsity_detector (
                .activation(act_pipe_0),
                .weight(weight_pipe_0),
                .skip(sparsity_skip)
            );
        end else begin : no_sparsity
            assign sparsity_skip = 1'b0;
        end
    endgenerate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            act_pipe_1    <= {WIDTH{1'b0}};
            weight_pipe_1 <= {WIDTH{1'b0}};
            mode_pipe_1   <= 3'b111;
            valid_pipe_1  <= 1'b0;
            skip_pipe_1   <= 1'b0;
        end else begin
            act_pipe_1    <= act_pipe_0;
            weight_pipe_1 <= weight_pipe_0;
            mode_pipe_1   <= mode_pipe_0;
            valid_pipe_1  <= valid_pipe_0;
            skip_pipe_1   <= valid_pipe_0 & sparsity_skip;
        end
    end

    //======================================================================
    // Pipeline Stage 1a: Control-path latency match for the multiplier's
    // internal pipeline register (mixed_precision_mult: product <=
    // approx_product). act_pipe_1/weight_pipe_1 feed the multiplier at
    // this cycle; mult_product (its output) will not be valid until the
    // NEXT cycle, one stage later than valid_pipe_1/mode_pipe_1/
    // skip_pipe_1 currently reflect. This stage delays the control
    // signals by that same extra cycle so they stay paired with the
    // correct data sample once mult_product arrives.
    //======================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mode_pipe_1a  <= 3'b111;
            valid_pipe_1a <= 1'b0;
            skip_pipe_1a  <= 1'b0;
        end else begin
            mode_pipe_1a  <= mode_pipe_1;
            valid_pipe_1a <= valid_pipe_1;
            skip_pipe_1a  <= skip_pipe_1;
        end
    end

    //======================================================================
    // Pipeline Stage 2: Mixed-Precision Core Array Execution
    //======================================================================
    mixed_precision_mult #(
        .WIDTH(WIDTH)
    ) u_multiplier (
        .clk(clk),
        .rst_n(rst_n),
        .activation(act_pipe_1),
        .weight(weight_pipe_1),
        .precision_mode(mode_pipe_1),
        .product(mult_product),
        .actual_error(error_actual)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            product_pipe_2      <= {(2*WIDTH){1'b0}};
            error_actual_pipe_2 <= {(2*WIDTH){1'b0}};
            mode_pipe_2         <= 3'b111;
            valid_pipe_2        <= 1'b0;
            skip_pipe_2         <= 1'b0;
        end else begin
            product_pipe_2      <= mult_product;
            error_actual_pipe_2 <= error_actual;
            // FIXED: was mode_pipe_1/valid_pipe_1/skip_pipe_1 (1 cycle
            // too shallow vs mult_product's true latency). Now sourced
            // from the *_pipe_1a stage added above so control and data
            // arrive here describing the same input sample.
            mode_pipe_2         <= mode_pipe_1a;
            valid_pipe_2        <= valid_pipe_1a;
            skip_pipe_2         <= skip_pipe_1a;
        end
    end
    
    //======================================================================
    // Pipeline Stage 3: Real-Time LMS Correction & Hardened Delay Pipeline
    //======================================================================
    generate
        if (ERROR_RECOVERY_EN) begin : gen_error_recovery
            error_recovery #(
                .WIDTH(2*WIDTH)
            ) u_error_recovery (
                .clk(clk),
                .rst_n(rst_n),
                .approx_product(product_pipe_2),
                .actual_error(error_actual_pipe_2),
                .precision_mode(mode_pipe_2),
                .hist_update_en(
                valid_pipe_2 &&
                ~skip_pipe_2 &&
                !(mode_pipe_2[2] && mode_pipe_2[1])
                      ),
                .corrected_product(mult_corrected),
                .predicted_error(error_pred),
                .error_mag(error_estimate)
            );
        end else begin : no_error_recovery
            assign mult_corrected = product_pipe_2;
            assign error_pred     = {(2*WIDTH){1'b0}};
            assign error_estimate = 8'b0;
        end
    endgenerate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            corrected_pipe_3         <= {(2*WIDTH){1'b0}};
            valid_pipe_3             <= 1'b0;
            skip_pipe_3              <= 1'b0;
            mode_pipe_3              <= 3'b111;

            corrected_pipe_3_delayed <= {(2*WIDTH){1'b0}};
            valid_pipe_3_delayed     <= 1'b0;
            skip_pipe_3_delayed      <= 1'b0;
            mode_pipe_3_delayed      <= 3'b111;
        end else begin
            corrected_pipe_3         <= mult_corrected;
            valid_pipe_3             <= valid_pipe_2;
            skip_pipe_3              <= skip_pipe_2;
            mode_pipe_3              <= mode_pipe_2;

            corrected_pipe_3_delayed <= corrected_pipe_3;
            valid_pipe_3_delayed     <= valid_pipe_3;
            skip_pipe_3_delayed      <= skip_pipe_3;
            mode_pipe_3_delayed      <= mode_pipe_3;
        end
    end

    //======================================================================
    // Pipeline Stage 4: Signed Accumulation Core Matrix
    //======================================================================
    wire signed [2*WIDTH:0]   s_full_product = $signed({1'b0, corrected_pipe_3_delayed});
    wire signed [ACC_WIDTH:0] s_product      = s_full_product[ACC_WIDTH:0];

    wire signed [ACC_WIDTH:0] s_accumulator  = $signed({1'b0, accumulator});
    wire signed [ACC_WIDTH:0] acc_sum        = s_accumulator + s_product;

    wire acc_overflow = (accumulator[ACC_WIDTH-1] == s_product[ACC_WIDTH-1]) &&
                        (acc_sum[ACC_WIDTH-1] != accumulator[ACC_WIDTH-1]);

    always @(*) begin
        if (acc_clear) begin
            acc_next = {ACC_WIDTH{1'b0}};
        end else if (acc_load) begin
            acc_next = acc_load_val;
        end else if (valid_pipe_3_delayed) begin
            if (skip_pipe_3_delayed) begin
                acc_next = accumulator;
            end else if (acc_overflow) begin
                acc_next = (accumulator[ACC_WIDTH-1]) ? {1'b1, {(ACC_WIDTH-1){1'b0}}} : {1'b0, {(ACC_WIDTH-1){1'b1}}};
            end else begin
                acc_next = acc_sum[ACC_WIDTH-1:0];
            end
        end else begin
            acc_next = accumulator;
        end
    end
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            accumulator   <= {ACC_WIDTH{1'b0}};
            valid_pipe_4  <= 1'b0;
            skip_pipe_4   <= 1'b0;
            mode_pipe_4   <= 3'b111;
        end else begin
            if (valid_pipe_3_delayed || acc_clear || acc_load) begin
                                    $display(
                        "DUT: valid=%b skip=%b mode=%b add=%d acc=%d next=%d",
                        valid_pipe_3_delayed,
                        skip_pipe_3_delayed,
                        mode_pipe_3_delayed,
                        corrected_pipe_3_delayed,
                        accumulator,
                        acc_next
                        );
                accumulator   <= acc_next;
            end
            valid_pipe_4  <= valid_pipe_3_delayed;
            skip_pipe_4   <= valid_pipe_3_delayed & skip_pipe_3_delayed;
            mode_pipe_4   <= mode_pipe_3_delayed;
        end
    end

    //======================================================================
    // Synchronous Registered Output Assignments
    //======================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_out       <= {ACC_WIDTH{1'b0}};
            acc_out_valid <= 1'b0;
            skip_pipe_5   <= 1'b0;
            mode_pipe_5   <= 3'b111;
        end else begin
            acc_out       <= accumulator;
            acc_out_valid <= valid_pipe_4;
            skip_pipe_5   <= skip_pipe_4;
            mode_pipe_5   <= mode_pipe_4;
        end
    end
        
    assign skip_flag   = skip_pipe_5;
    assign active_mode = mode_pipe_5;

endmodule