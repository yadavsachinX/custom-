`timescale 1ns/1ps

module tb_samac_stats;
    localparam WIDTH = 16, ACC_WIDTH = 32, CLK_PERIOD = 10;
    localparam int NUM_SAMPLES = 2000;

    // Constant boundary rails matching the DUT architecture
    localparam signed [ACC_WIDTH-1:0] ACC_MAX = {1'b0, {(ACC_WIDTH-1){1'b1}}};
    localparam signed [ACC_WIDTH-1:0] ACC_MIN = {1'b1, {(ACC_WIDTH-1){1'b0}}};

    logic clk = 0, rst_n;
    logic [2:0] layer_config;
    logic config_valid, input_valid, acc_clear, acc_load;
    logic [WIDTH-1:0] activation, weight;
    logic [ACC_WIDTH-1:0] acc_load_val;
    
    wire [ACC_WIDTH-1:0] acc_out;
    wire acc_out_valid, skip_flag;
    wire [2:0] active_mode;
    wire [7:0] error_estimate;

    always #(CLK_PERIOD/2) clk = ~clk;

    // DUT Instantiation
    samac_top #(.WIDTH(WIDTH), .ACC_WIDTH(ACC_WIDTH), .SPARSITY_EN(1), .ERROR_RECOVERY_EN(1)) dut (
        .clk(clk), .rst_n(rst_n), .layer_config(layer_config), .config_valid(config_valid),
        .activation(activation), .weight(weight), .input_valid(input_valid),
        .acc_clear(acc_clear), .acc_load(acc_load), .acc_load_val(acc_load_val),
        .acc_out(acc_out), .acc_out_valid(acc_out_valid), .skip_flag(skip_flag),
        .active_mode(active_mode), .error_estimate(error_estimate)
    );

    // Per-mode stat accumulators: index 0..7 by active_mode
    real    sum_abs_ed  [0:7];
    real    sum_sq_ed   [0:7];
    real    sum_rel_ed  [0:7];
    int     rel_samples [0:7];
    int     n_samples   [0:7];

    // Global Accumulators
    real    g_sum_abs_ed = 0, g_sum_sq_ed = 0, g_sum_rel_ed = 0;
    int     g_rel_samples = 0, g_n_samples = 0;

    // ------------------------------------------------------------
    // Binomial-distributed random generator (sum of N Bernoulli trials)
    // ------------------------------------------------------------
    function automatic bit [WIDTH-1:0] binomial_rand(int trials = 32, real p = 0.5);
        int k = 0;
        real r;
        for (int i = 0; i < trials; i++) begin
            r = $urandom_range(0, 1000) / 1000.0;
            if (r < p) k++;
        end
        return bit'(k) << (WIDTH - $clog2(trials+1));
    endfunction

    // ------------------------------------------------------------
    // Single transaction: flush, drive, wait, and isolate
    // ------------------------------------------------------------
    task automatic run_one(input bit [WIDTH-1:0] a, w, input bit [2:0] mode_dbg);
        bit signed [ACC_WIDTH-1:0] expected;
        bit signed [2*WIDTH-1:0]   prod;
        bit signed [ACC_WIDTH:0]   sum_ext;
        int diff;
        real ed_r;
        int m;

        // 1. Core State Clean: Issue a clear and hold to purge old datapath tails
        activation = 0; weight = 0; input_valid = 0; acc_clear = 1;
        repeat (2) @(posedge clk);
        acc_clear = 0;
        
        // Let pipeline bubbles completely clear out the internal valid pipelines (7+ stages)
        repeat (8) @(posedge clk);

        // 2. Vector Execution: Drive single isolated MAC transaction
        activation = a; weight = w; input_valid = 1;
        @(posedge clk);
        input_valid = 0; 
        activation  = 0;
        weight      = 0;

        // 3. Output Isolation: Wait for this exact data frame to retire to the port boundaries
        wait (acc_out_valid === 1'b1);
        @(negedge clk); // Settle safely past the sampling edge

        // 4. Ideal Scoreboard Tracking Model (with saturation check mapping)
        prod = $signed(a) * $signed(w);
        
        // Exact saturation clamp handling matching hardware limits
        sum_ext = 32'd0 + ((a == 0 || w == 0) ? 32'd0 : prod); // Sparsity bypass mapping
        if (sum_ext > $signed({1'b0, {(ACC_WIDTH-1){1'b1}}})) begin
            expected = ACC_MAX;
        end else if (sum_ext < $signed({1'b1, {(ACC_WIDTH-1){1'b0}}})) begin
            expected = ACC_MIN;
        end else begin
            expected = sum_ext[ACC_WIDTH-1:0];
        end

        diff = $signed(acc_out) - expected;
        ed_r = real'(diff);
        m    = active_mode;

        // 5. Statistics Mapping Logs
        n_samples[m]++;      g_n_samples++;
        sum_abs_ed[m] += (ed_r < 0) ? -ed_r : ed_r;   g_sum_abs_ed += (ed_r < 0) ? -ed_r : ed_r;
        sum_sq_ed[m]  += ed_r * ed_r;                 g_sum_sq_ed  += ed_r * ed_r;
        
        if (expected != 0) begin
            real rel = ((ed_r < 0) ? -ed_r : ed_r) / real'((expected < 0) ? -expected : expected);
            sum_rel_ed[m] += rel; rel_samples[m]++;
            g_sum_rel_ed  += rel; g_rel_samples++;
        end

        $display("[SAMPLE] a=%0d w=%0d mode=%0d acc_out=%0d expected=%0d diff=%0d",
                   a, w, m, $signed(acc_out), expected, diff);
    endtask

    // ------------------------------------------------------------
    // Main Orchestration Simulation Thread
    // ------------------------------------------------------------
    initial begin
        // Local dynamic workspace reporting hooks
        real med, nmed, mred, rmse;
        real g_med, g_nmed, g_mred, g_rmse;

        // Initialize internal arrays
        for (int i = 0; i < 8; i++) begin
            sum_abs_ed[i]  = 0.0; sum_sq_ed[i] = 0.0; sum_rel_ed[i] = 0.0;
            rel_samples[i] = 0;   n_samples[i] = 0;
        end

        layer_config = 3'b111; config_valid = 0; rst_n = 0;
        acc_clear = 0; acc_load = 0; acc_load_val = 0;
        activation = 0; weight = 0; input_valid = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        $display("[START] Uniform/Binomial mixed characterization run, N=%0d", NUM_SAMPLES);

        for (int i = 0; i < NUM_SAMPLES; i++) begin
            bit [WIDTH-1:0] a, w;
            
            // Fixed data generation scheme: mix uniform space distributions 
            // to ensure true numerical density hits the multiplier arrays
            if (i % 2 == 0) begin
                a = $urandom_range(1, 16'hFFFF);
                w = $urandom_range(1, 16'hFFFF);
            end else begin
                a = binomial_rand(32, 0.5) >> 4; 
                w = binomial_rand(32, 0.5) >> 4;
            end
            
            // Enforce explicit bounds fallback to keep out of sparse short-circuits
            if (a == 0) a = 16'd12;
            if (w == 0) w = 16'd85;

            run_one(a, w, 3'bxxx);
        end

        // Output formatting
        $display("=========================================================");
        $display("PER-MODE APPROXIMATE COMPUTING METRICS");
        $display("=========================================================");
        for (int m = 0; m < 8; m++) begin
            if (n_samples[m] > 0) begin
                med  = sum_abs_ed[m] / real'(n_samples[m]);
                nmed = med / (2.0**(ACC_WIDTH-1));
                mred = (rel_samples[m] > 0) ? sum_rel_ed[m] / real'(rel_samples[m]) : 0.0;
                rmse = $sqrt(sum_sq_ed[m] / real'(n_samples[m]));
                $display("Mode %0d (N=%0d): MED=%0.4f  NMED=%0.6f  MRED=%0.6f%%  RMS-ED=%0.4f",
                          m, n_samples[m], med, nmed, mred*100.0, rmse);
            end
        end

        if (g_n_samples > 0) begin
            g_med  = g_sum_abs_ed / real'(g_n_samples);
            g_nmed = g_med / (2.0**(ACC_WIDTH-1));
            g_mred = (g_rel_samples > 0 ? g_sum_rel_ed / real'(g_rel_samples) : 0.0) * 100.0;
            g_rmse = $sqrt(g_sum_sq_ed / real'(g_n_samples));
        end else begin
            g_med = 0; g_nmed = 0; g_mred = 0; g_rmse = 0;
        end

        $display("=========================================================");
        $display("OVERALL: MED=%0.4f  NMED=%0.6f  MRED=%0.6f%%  RMS-ED=%0.4f  N=%0d",
                  g_med, g_nmed, g_mred, g_rmse, g_n_samples);
        $display("=========================================================");
        $finish;
    end
endmodule