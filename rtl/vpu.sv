module vpu #(
    parameter int DATA_WIDTH  = 32,  // accumulator / SRAM word width
    parameter int QUANT_WIDTH = 8    // quantized output width (INT8 activations)
)(
    input  logic                         clk,
    input  logic                         reset,

    input  logic                         vpu_en,    // 0 = bypass, pass aligned_acc straight through
    input  logic [3:0]                   vpu_mode,  // [0]=reserved [1]=relu_en [2]=quant_en [3]=reserved

    input  logic signed [DATA_WIDTH-1:0] aligned_acc,    // from unskew buffer

    output logic        [DATA_WIDTH-1:0] post_proc_data  // to SRAM
);

    logic signed [DATA_WIDTH-1:0]  relu_out;
    logic signed [QUANT_WIDTH-1:0] quant_clamped;

    localparam signed [DATA_WIDTH-1:0] QUANT_MAX =  (1 <<< (QUANT_WIDTH-1)) - 1;  // 127 for INT8
    localparam signed [DATA_WIDTH-1:0] QUANT_MIN = -(1 <<< (QUANT_WIDTH-1));      // -128 for INT8

    // Stage 1: optional ReLU
    always_comb relu_out = (vpu_mode[1] && aligned_acc < 0) ? '0 : aligned_acc;

    // Stage 2: optional quantize — saturate to INT8 range, sign-extend back to DATA_WIDTH
    always_comb begin
        if (relu_out > QUANT_MAX)      quant_clamped = QUANT_MAX[QUANT_WIDTH-1:0];
        else if (relu_out < QUANT_MIN) quant_clamped = QUANT_MIN[QUANT_WIDTH-1:0];
        else                           quant_clamped = relu_out[QUANT_WIDTH-1:0];
    end

    // Registered output, one pipeline stage, consistent with skew/PE/unskew
    always_ff @(posedge clk) begin
        if (reset) begin
            post_proc_data <= '0;
        end else if (!vpu_en) begin
            post_proc_data <= aligned_acc;
        end else if (vpu_mode[2]) begin
            post_proc_data <= {{(DATA_WIDTH-QUANT_WIDTH){quant_clamped[QUANT_WIDTH-1]}}, quant_clamped};
        end else begin
            post_proc_data <= relu_out;
        end
    end

endmodule