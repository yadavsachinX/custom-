`timescale 1ns/1ps

module tb_leading_zero_detector;

    parameter WIDTH = 16;

    reg  [WIDTH-1:0] data;
    wire [3:0]       lz_count;
    wire [1:0]       magnitude_class;

    // Instantiate UUT
    leading_zero_detector #(.WIDTH(WIDTH)) uut (
        .data(data),
        .lz_count(lz_count),
        .magnitude_class(magnitude_class)
    );

    initial begin
        $display("================================================================");
        $display(" RUNNING LEADING ZERO DETECTOR MAGNITUDE SWEEP");
        $display("================================================================");
        $display(" Input Data (Hex) | LZ Count | Mag Class | Interpretation ");
        $display("----------------------------------------------------------------");

        // Testcase 1: All Zeros
        data = 16'h0000; #10;
        $display("    16'h%h      |    %2d    |    %2b     | Small (All Zeros)", data, lz_count, magnitude_class);

        // Testcase 2: Data = 255 (The 8-bit Aggressive Truncation Limit)
        data = 16'd255; #10; // 16'b0000_0000_1111_1111
        $display("    16'h%h      |    %2d    |    %2b     | Small (< 256)", data, lz_count, magnitude_class);

        // Testcase 3: Data = 256 (Boundary step up)
        data = 16'd256; #10; // 16'b0000_0001_0000_0000
        $display("    16'h%h      |    %2d    |    %2b     | Medium (256 - 4095)", data, lz_count, magnitude_class);

        // Testcase 4: Mid range check
        data = 16'h0FFF; #10; // 4095
        $display("    16'h%h      |    %2d    |    %2b     | Medium (256 - 4095)", data, lz_count, magnitude_class);

        // Testcase 5: Large boundary drop
        data = 16'd4096; #10; // 16'b0001_0000_0000_0000
        $display("    16'h%h      |    %2d    |    %2b     | Large (>= 4096)", data, lz_count, magnitude_class);

        // Testcase 6: Max input value
        data = 16'hFFFF; #10; 
        $display("    16'h%h      |    %2d    |    %2b     | Large (Max Value)", data, lz_count, magnitude_class);

        $display("================================================================");
        $finish;
    end

endmodule