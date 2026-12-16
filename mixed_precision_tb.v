`timescale 1ns/1ps

module mixed_precision_tb;

    parameter WIDTH = 16;
    
    reg                   clk;
    reg                   rst_n;
    reg  [WIDTH-1:0]      activation;
    reg  [WIDTH-1:0]      weight;
    reg  [2:0]            precision_mode; 

    wire [2*WIDTH-1:0]     product;
    wire [2*WIDTH-1:0]     actual_error;

    // Instantiate the Netlist
    mixed_precision_mult uut (
        .clk(clk),
        .rst_n(rst_n),
        .activation(activation),
        .weight(weight),
        .precision_mode(precision_mode),
        .product(product),
        .actual_error(actual_error)
    );

    // Generate Clock (50MHz)
    always #10 clk = ~clk;

    initial begin
        clk = 0;
        rst_n = 0;
        activation = 0;
        weight = 0;
        precision_mode = 3'b001; // Set to Mode 1 directly for verification

        $dumpfile("switching_activity.vcd");
        $dumpvars(0, mixed_precision_tb.uut); 

        $display("=========================================================");
        $display("   LAUNCHING GATE-LEVEL WORKLOAD SIMULATION RUN");
        $display("=========================================================\n");

        #40;
        rst_n = 1;
        #20;

        repeat (1000) begin
            @(posedge clk);
            activation = $random % (1 << WIDTH);
            weight     = $random % (1 << WIDTH);
        end

        #100;

        $display("\n[SUCCESS] Workload finished. Closing VCD toggle matrix dump.");
        $dumpoff; 
        $finish;  
    end

endmodule
