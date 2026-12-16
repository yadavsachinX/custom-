`timescale 1ns / 1ps

module tb_approx_4to2_compressor;

    reg  [3:0] in;
    wire sum;
    wire carry;
    wire [3:0] reordered_out;

    // Instantiate DUT
    approx_4to2_compressor DUT (
        .in(in),
        .sum(sum),
        .carry(carry),
        .reordered_out(reordered_out)
    );

    integer i;

    initial begin
        $display("------------------------------------------------------------");
        $display(" Time | In  | Reordered | Sum | Carry");
        $display("------------------------------------------------------------");

        for (i = 0; i < 16; i = i + 1) begin
            in = i;
            #10;
            $display("%4t | %b |    %b    |  %b  |   %b",
                     $time, in, reordered_out, sum, carry);
        end

        $display("------------------------------------------------------------");
        $finish;
    end

endmodule