module pe #(
    parameter int ACT_WIDTH = 8,
    parameter int ACC_WIDTH = 32
)(
    input  logic                         clk,
    input  logic                         reset,
    input  logic                         load_wgt,
    input  logic signed [ACT_WIDTH-1:0]  wgt_in,
    input  logic signed [ACT_WIDTH-1:0]  act_in,
    input  logic signed [ACC_WIDTH-1:0]  acc_in,
    output logic signed [ACT_WIDTH-1:0]  act_out,
    output logic signed [ACC_WIDTH-1:0]  acc_out
);

    logic signed [ACT_WIDTH-1:0] wgt_reg;

    always_ff @(posedge clk) begin
        if (reset) begin
            wgt_reg <= '0;
            act_out <= '0;
            acc_out <= '0;
        end else begin
            if (load_wgt) begin
                wgt_reg <= wgt_in;
            end
            act_out <= act_in;   // pass activation east, registered (this is what creates
                                 // the one-cycle-per-hop propagation the skew buffer expects)
            // Explicit widening casts avoid relying on implicit sign-extension rules,
            // which some tools apply inconsistently across sim vs. synthesis
            acc_out <= acc_in + (ACC_WIDTH'(act_in) * ACC_WIDTH'(wgt_reg));
        end
    end

endmodule