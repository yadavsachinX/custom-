`timescale 1ns/1ps

module precision_selector (
    input  wire [1:0]       act_magnitude,    // 00=small, 01=medium, 10=large
    input  wire [1:0]       weight_magnitude, // 00=small, 01=medium, 10=large
    input  wire [2:0]       layer_config,     // External configuration override
    input  wire             config_valid,     // Assert high to bypass auto-precision
    output reg  [2:0]     precision_mode    // Selected runtime mode out to multiplier
);

    //=========================================================================
    // Combinational Precision Mode Resolution Matrix
    //=========================================================================
    always @(*) begin
        if (config_valid) begin
            // Manual Register Override (Static Layer Configuration)
            precision_mode = layer_config;
        end else begin
            // Automatic Runtime Selection based on measured input dynamics
            case ({weight_magnitude, act_magnitude})
                // ------------------------------------------------------------
                // Weight is Small (00)
                // ------------------------------------------------------------
                4'b00_00: precision_mode = 3'b000;  // W=Small,  A=Small  -> Soft Approx Both
                4'b00_01: precision_mode = 3'b001;  // W=Small,  A=Medium -> Aggressive Approx Both
                4'b00_10: precision_mode = 3'b010;  // W=Small,  A=Large  -> W Approx (Soft), A Exact
                
                // ------------------------------------------------------------
                // Weight is Medium (01)
                // ------------------------------------------------------------
                4'b01_00: precision_mode = 3'b001;  // W=Medium, A=Small  -> Aggressive Approx Both
                4'b01_01: precision_mode = 3'b011;  // W=Medium, A=Medium -> W Approx (Aggressive), A Exact
                4'b01_10: precision_mode = 3'b100;  // W=Medium, A=Large  -> W Exact, A Approx (Soft)
                
                // ------------------------------------------------------------
                // Weight is Large (10)
                // ------------------------------------------------------------
                4'b10_00: precision_mode = 3'b010;  // W=Large,  A=Small  -> W Approx (Soft), A Exact
                4'b10_01: precision_mode = 3'b100;  // W=Large,  A=Medium -> W Exact, A Approx (Soft)
                4'b10_10: precision_mode = 3'b110;  // W=Large,  A=Large  -> True Exact Bypass Mode
                
                // ------------------------------------------------------------
                // Safety Boundaries (Handles unmapped 2'b11 states)
                // ------------------------------------------------------------
                default:  precision_mode = 3'b111;  // Exact Safeguard Output
            endcase
        end
    end

endmodule