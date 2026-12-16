`timescale 1ns/1ps
//////////////////////////////////////////////////////////////////////////////
// Testbench: tb_mixed_precision_mult
// Purpose:
//   Self-checking TB for mixed_precision_mult.
//   Checks:
//     1) product always matches activation*weight exactly when
//        precision_mode = 3'b111 (exact mode) -> should ALWAYS pass.
//     2) For approximate modes (000-101), flags if product deviates
//        from the exact product as expected. NOTE: with the current
//        RTL (approx_product tied to exact_product), this will NOT
//        deviate -> the TB will print a WARNING telling you the
//        approximate path is not implemented yet.
//     3) actual_error is checked against (exact - product) for
//        consistency.
//////////////////////////////////////////////////////////////////////////////

module tb_mixed_precision_mult;

    parameter WIDTH = 16;

    reg                   clk;
    reg                   rst_n;
    reg  [WIDTH-1:0]      activation;
    reg  [WIDTH-1:0]      weight;
    reg  [2:0]            precision_mode;
    wire [2*WIDTH-1:0]    product;
    wire [2*WIDTH-1:0]    actual_error;

    integer errors;
    integer approx_modes_that_matched_exact;
    integer total_approx_checks;
    integer i, m;

    reg [2*WIDTH-1:0] expected_exact;

    mixed_precision_mult #(.WIDTH(WIDTH)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .activation(activation),
        .weight(weight),
        .precision_mode(precision_mode),
        .product(product),
        .actual_error(actual_error)
    );

    // clock, unused by DUT but kept for interface completeness
    initial clk = 0;
    always #5 clk = ~clk;

    task run_case(input [WIDTH-1:0] a, input [WIDTH-1:0] w, input [2:0] mode);
    begin
        activation     = a;
        weight         = w;
        precision_mode = mode;
        #1; // allow combinational settle

        expected_exact = a * w;

        // Check error field consistency: actual_error should equal
        // (exact_product - product) regardless of mode.
        if (actual_error !== (expected_exact - product)) begin
            errors = errors + 1;
            $display("[FAIL] a=%0d w=%0d mode=%b : actual_error=%0d expected=%0d",
                      a, w, mode, actual_error, expected_exact - product);
        end

        if (mode == 3'b111) begin
            // Exact mode must always equal a*w
            if (product !== expected_exact) begin
                errors = errors + 1;
                $display("[FAIL] Exact mode mismatch: a=%0d w=%0d product=%0d expected=%0d",
                          a, w, product, expected_exact);
            end
        end else begin
            // Approximate modes: track whether they actually diverge
            total_approx_checks = total_approx_checks + 1;
            if (product === expected_exact) begin
                approx_modes_that_matched_exact = approx_modes_that_matched_exact + 1;
            end
        end

        $display("a=%5d w=%5d mode=%b | product=%8d exact=%8d error=%0d",
                  a, w, mode, product, expected_exact, actual_error);
    end
    endtask

    initial begin
        errors = 0;
        approx_modes_that_matched_exact = 0;
        total_approx_checks = 0;
        rst_n = 1;

        $display("---------------------------------------------------------");
        $display(" mixed_precision_mult testbench starting");
        $display("---------------------------------------------------------");

        // Directed corner cases across all 8 modes
        for (m = 0; m < 8; m = m + 1) begin
            run_case(16'd0,     16'd0,     m[2:0]);
            run_case(16'hFFFF,  16'hFFFF,  m[2:0]);
            run_case(16'h00FF,  16'h00FF,  m[2:0]);
            run_case(16'hAAAA,  16'h5555,  m[2:0]);
            run_case(16'h1234,  16'h5678,  m[2:0]);
        end

        // Randomized sweep
        for (i = 0; i < 50; i = i + 1) begin
            run_case($random, $random, $random % 8);
        end

        $display("---------------------------------------------------------");
        $display(" SUMMARY");
        $display(" Consistency errors (actual_error mismatch or exact-mode fail): %0d", errors);
        $display(" Approx-mode cases checked: %0d", total_approx_checks);
        $display(" Approx-mode cases that exactly matched a*w: %0d", approx_modes_that_matched_exact);

        if (total_approx_checks > 0 &&
            approx_modes_that_matched_exact == total_approx_checks) begin
            $display("---------------------------------------------------------");
            $display(" WARNING: EVERY approximate-mode case matched the exact");
            $display(" product bit-for-bit. This means approx_product is not");
            $display(" actually approximating anything -- confirms the RTL");
            $display(" placeholder (assign approx_product = exact_product;)");
            $display(" has not been replaced with a real compressor tree.");
            $display("---------------------------------------------------------");
        end

        if (errors == 0)
            $display("RESULT: PASS (no consistency errors) -- but see WARNING above if present");
        else
            $display("RESULT: FAIL (%0d consistency errors)", errors);

        $finish;
    end

endmodule