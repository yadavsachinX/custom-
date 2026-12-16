`timescale 1ns / 1ps

module tb_sparsity_detector;

    parameter WIDTH = 16;

    reg  [WIDTH-1:0] activation;
    reg  [WIDTH-1:0] weight;
    wire skip;

    // Instantiate DUT
    sparsity_detector #(
        .WIDTH(WIDTH)
    ) DUT (
        .activation(activation),
        .weight(weight),
        .skip(skip)
    );

    initial begin
        $display("---------------------------------------------------------------");
        $display(" Time | Activation | Weight | Skip");
        $display("---------------------------------------------------------------");

        // Both zero
        activation = 16'h0000;
        weight     = 16'h0000;
        #10;
        $display("%4t | %h | %h | %b", $time, activation, weight, skip);

        // Activation zero
        activation = 16'h0000;
        weight     = 16'h1234;
        #10;
        $display("%4t | %h | %h | %b", $time, activation, weight, skip);

        // Weight zero
        activation = 16'h5678;
        weight     = 16'h0000;
        #10;
        $display("%4t | %h | %h | %b", $time, activation, weight, skip);

        // Both non-zero
        activation = 16'h1234;
        weight     = 16'h5678;
        #10;
        $display("%4t | %h | %h | %b", $time, activation, weight, skip);

        // Single-bit activation
        activation = 16'h0001;
        weight     = 16'h8000;
        #10;
        $display("%4t | %h | %h | %b", $time, activation, weight, skip);

        // Random values
        activation = 16'hABCD;
        weight     = 16'h1357;
        #10;
        $display("%4t | %h | %h | %b", $time, activation, weight, skip);

        // Activation all ones
        activation = 16'hFFFF;
        weight     = 16'h0001;
        #10;
        $display("%4t | %h | %h | %b", $time, activation, weight, skip);

        $display("---------------------------------------------------------------");
        $finish;
    end

endmodule