module skew_buffer #(
    parameter int NUM_LANES  = 4,
    parameter int LANE_WIDTH = 8,
    parameter int DATA_WIDTH = NUM_LANES * LANE_WIDTH   // 32
)(
    input  logic                  clk,
    input  logic                  reset,
    input  logic [DATA_WIDTH-1:0] act_vec,
    output logic [DATA_WIDTH-1:0] staggered_act
);

    genvar i;
    generate
        for (i = 0; i < NUM_LANES; i++) begin : lane_gen

            logic [LANE_WIDTH-1:0] lane_in;
            assign lane_in = act_vec[i*LANE_WIDTH +: LANE_WIDTH];

            if (i == 0) begin : no_delay
                // Row 0 is the reference lane: +0 cycles, straight passthrough
                assign staggered_act[i*LANE_WIDTH +: LANE_WIDTH] = lane_in;

            end else begin : delayed
                // Row i needs exactly i cycles of delay — a small shift
                // register chain, depth = i, specific to this lane only
                logic [LANE_WIDTH-1:0] delay_chain [0:i-1];

                always_ff @(posedge clk) begin
                    if (reset) begin
                        for (int k = 0; k < i; k++) begin
                            delay_chain[k] <= '0;
                        end
                    end else begin
                        delay_chain[0] <= lane_in;
                        for (int k = 1; k < i; k++) begin
                            delay_chain[k] <= delay_chain[k-1];
                        end
                    end
                end

                assign staggered_act[i*LANE_WIDTH +: LANE_WIDTH] = delay_chain[i-1];
            end
        end
    endgenerate

endmodule