module unskew_buffer #(
    parameter int NUM_LANES  = 4,
    parameter int LANE_WIDTH = 32,                      // INT32 accumulator per column
    parameter int DATA_WIDTH = NUM_LANES * LANE_WIDTH   // 128, matches acc_south
)(
    input  logic                   clk,
    input  logic                   reset,
    input  logic [DATA_WIDTH-1:0]  acc_south,    // from MXU, 4 columns x 32-bit
    output logic [LANE_WIDTH-1:0]  aligned_acc   // to VPU, one column per cycle
);

    logic [LANE_WIDTH-1:0] realigned [0:NUM_LANES-1];

    genvar i;
    generate
        for (i = 0; i < NUM_LANES; i++) begin : lane_gen

            logic [LANE_WIDTH-1:0] lane_in;
            assign lane_in = acc_south[i*LANE_WIDTH +: LANE_WIDTH];

            localparam int DELAY = NUM_LANES - 1 - i;   // mirror of skew_buffer: column 0 gets MOST delay

            if (DELAY == 0) begin : no_delay
                assign realigned[i] = lane_in;
            end else begin : delayed
                logic [LANE_WIDTH-1:0] delay_chain [0:DELAY-1];

                always_ff @(posedge clk) begin
                    if (reset) begin
                        for (int k = 0; k < DELAY; k++) delay_chain[k] <= '0;
                    end else begin
                        delay_chain[0] <= lane_in;
                        for (int k = 1; k < DELAY; k++) delay_chain[k] <= delay_chain[k-1];
                    end
                end

                assign realigned[i] = delay_chain[DELAY-1];
            end
        end
    endgenerate

    // Round-robin serializer: 128-bit realigned bus -> one 32-bit word per
    // cycle, to match the single aligned_acc(31:0) port the diagram shows
    logic [1:0] sel;
    always_ff @(posedge clk) begin
        if (reset) sel <= '0;
        else       sel <= sel + 1'b1;
    end

    assign aligned_acc = realigned[sel];

endmodule