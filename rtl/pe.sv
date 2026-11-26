module pe #(
    parameter int DATA_WIDTH = 8,   // INT8 inputs (weights and activations)
    parameter int ACC_WIDTH  = 32   // INT32 accumulator width (prevents overflow)
) (
    input  logic                         clk,
    input  logic                         reset,
    input  logic                         load_wgt, // 1 = Latch new weight into wgt_reg
    input  logic signed [DATA_WIDTH-1:0] wgt_in,   // Weight value from SRAM
    input  logic signed [DATA_WIDTH-1:0] act_in,   // Activation streaming from West
    input  logic signed [ACC_WIDTH-1:0]  acc_in,   // Running sum streaming from North
    output logic signed [DATA_WIDTH-1:0] act_out,  // Forwarded activation to East
    output logic signed [ACC_WIDTH-1:0]  acc_out   // Updated running sum to South
);

    logic signed [DATA_WIDTH-1:0] wgt_reg; // weight register
    logic signed [DATA_WIDTH-1:0] act_reg; // Horizontal pipeline register
    logic signed [ACC_WIDTH-1:0]  acc_reg; // accumulator register

    // Continuously drive outputs from internal registers
    assign act_out = act_reg;
    assign acc_out = acc_reg;

    // Synchronous Logic Block
    always_ff @(posedge clk) begin
        if (reset) begin
            wgt_reg <= '0;
            act_reg <= '0;
            acc_reg <= '0;
        end else begin
            // 1. Weight Configuration Phase
            if (load_wgt) begin
                wgt_reg <= wgt_in;
            end
            
            // 2. Systolic Forwarding & MAC Execution Phase
            act_reg <= act_in;
            
            // Perform 8-bit x 8-bit multiplication, sign-extend to 32 bits, and accumulate
            acc_reg <= acc_in + (ACC_WIDTH'(act_in) * ACC_WIDTH'(wgt_reg));
        end
    end

endmodule