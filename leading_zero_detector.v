`timescale 1ns/1ps

module leading_zero_detector #(
    parameter WIDTH = 16
)(
    input  wire [WIDTH-1:0] data,
    output wire [3:0]       lz_count,
    output wire [1:0]       magnitude_class  // 00=small, 01=medium, 10=large, 11=reserved
);

    reg [3:0] count;
    reg       found; 
    
    integer i;
    always @(*) begin
        // Safe 4-bit initialization: cap maximum default count at (WIDTH-1) i.e. 15
        count = 4'd15; 
        found = 1'b0;
        
        // Priority scan from MSB down to LSB
        for (i = WIDTH - 1; i >= 0; i = i - 1) begin
            if (!found && data[i]) begin
                count = WIDTH[3:0] - 1'b1 - i[3:0];
                found = 1'b1;
            end
        end
    end
    
    assign lz_count = count;
    
    //=========================================================================
    // Magnitude Classification Mapping
    // Small:  lz >= 8  (value < 256)      -> 2'b00
    // Medium: 4 <= lz < 8 (256 to 4095)   -> 2'b01
    // Large:  lz < 4   (value >= 4096)    -> 2'b10
    //=========================================================================
    assign magnitude_class = (count >= 4'd8) ? 2'b00 :   // Small
                             (count >= 4'd4) ? 2'b01 :   // Medium
                                               2'b10;     // Large

endmodule