`timescale 1ns/1ps

module tb_error_recovery;

    parameter WIDTH = 32;

    reg              clk;
    reg              rst_n;
    reg  [WIDTH-1:0] approx_product;
    reg  [WIDTH-1:0] actual_error;
    reg  [2:0]       precision_mode;
    
    wire [WIDTH-1:0] corrected_product;
    wire [WIDTH-1:0] predicted_error;
    wire [7:0]       error_mag;

    // Instantiate UUT
    error_recovery #(.WIDTH(WIDTH)) uut (
        .clk(clk),
        .rst_n(rst_n),
        .approx_product(approx_product),
        .actual_error(actual_error),
        .precision_mode(precision_mode),
        .corrected_product(corrected_product),
        .predicted_error(predicted_error),
        .error_mag(error_mag)
    );

    // Clock System
    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 0;
        approx_product = 32'd100000;
        actual_error   = 32'd0;
        precision_mode = 3'b000; // Approx mode active
        #20;
        rst_n = 1;
        #10;

        $display("================================================================");
        $display(" RUNNING ERROR RECOVERY TELEMETRY SWEEP");
        $display("================================================================");

        // Feed step input positive error
        $display("[T1] Injecting positive error = 8000");
        actual_error = 32'd8000; approx_product = 32'd100000; @(posedge clk);
        #1; $display("History Shift 1 -> Pred Error: %0d | Corrected: %0d", $signed(predicted_error), corrected_product);
        
        actual_error = 32'd0; @(posedge clk);
        #1; $display("History Shift 2 -> Pred Error: %0d | Corrected: %0d", $signed(predicted_error), corrected_product);
        
        actual_error = 32'd0; @(posedge clk);
        #1; $display("History Shift 3 -> Pred Error: %0d | Corrected: %0d | Mag telemetry: 8'h%h", $signed(predicted_error), corrected_product, error_mag);

        // Feed negative error to verify signed behavior
        $display("\n[T2] Injecting negative error = -16000");
        actual_error = -32'd16000; @(posedge clk);
        #1; $display("History Shift 1 -> Pred Error: %0d | Corrected: %0d", $signed(predicted_error), corrected_product);
        
        actual_error = 32'd0; @(posedge clk);
        #1; $display("History Shift 2 -> Pred Error: %0d | Corrected: %0d | Mag telemetry: 8'h%h", $signed(predicted_error), corrected_product, error_mag);

        // Test Exact Mode Bypass
        $display("\n[T3] Switching to Exact Mode 3'b110 (Bypass Protection)");
        precision_mode = 3'b110;
        #1; $display("Bypass Active -> Pred Error: %0d | Corrected: %0d (Must match approx_product directly)", $signed(predicted_error), corrected_product);

        $display("================================================================");
        $finish;
    end

endmodule