`timescale 1ns/1ps

module tb_precision_selector;

    reg  [1:0] act_magnitude;
    reg  [1:0] weight_magnitude;
    reg  [2:0] layer_config;
    reg        config_valid;
    wire [2:0] precision_mode;

    // Instantiate UUT
    precision_selector uut (
        .act_magnitude(act_magnitude),
        .weight_magnitude(weight_magnitude),
        .layer_config(layer_config),
        .config_valid(config_valid),
        .precision_mode(precision_mode)
    );

    initial begin
        $display("================================================================");
        $display(" RUNNING PRECISION SELECTOR DECISION MATRIX SWEEP");
        $display("================================================================");
        $display(" Config Valid | W_Mag | A_Mag | Layer CFG | Out Mode | Status");
        $display("----------------------------------------------------------------");

        // Case 1: Automatic Mode - Both Small
        config_valid = 0; layer_config = 3'b111;
        weight_magnitude = 2'b00; act_magnitude = 2'b00; #10;
        $display("      %1b       |  %2b   |  %2b   |    %3b    |   %3b    | %s", 
                 config_valid, weight_magnitude, act_magnitude, layer_config, precision_mode,
                 (precision_mode == 3'b000) ? "PASS" : "FAIL");

        // Case 2: Automatic Mode - High Dynamics (Large, Large)
        weight_magnitude = 2'b10; act_magnitude = 2'b10; #10;
        $display("      %1b       |  %2b   |  %2b   |    %3b    |   %3b    | %s", 
                 config_valid, weight_magnitude, act_magnitude, layer_config, precision_mode,
                 (precision_mode == 3'b110) ? "PASS" : "FAIL");

        // Case 3: Automatic Mode - Cross-Term (Medium, Large)
        weight_magnitude = 2'b01; act_magnitude = 2'b10; #10;
        $display("      %1b       |  %2b   |  %2b   |    %3b    |   %3b    | %s", 
                 config_valid, weight_magnitude, act_magnitude, layer_config, precision_mode,
                 (precision_mode == 3'b100) ? "PASS" : "FAIL");

        // Case 4: Forced Override - Override Asserted High
        config_valid = 1; layer_config = 3'b101;
        weight_magnitude = 2'b00; act_magnitude = 2'b00; #10; // Auto would want 3'b000
        $display("      %1b       |  %2b   |  %2b   |    %3b    |   %3b    | %s", 
                 config_valid, weight_magnitude, act_magnitude, layer_config, precision_mode,
                 (precision_mode == 3'b101) ? "PASS" : "FAIL (Override Ignored)");

        $display("================================================================");
        $finish;
    end

endmodule