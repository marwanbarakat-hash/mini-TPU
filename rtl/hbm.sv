module hbm #(
    localparam int HBM_ADDR_WIDTH = 32,
    localparam int HBM_DATA_WIDTH = 256,
    localparam int HBM_DEPTH      = 65536
)(
    input  logic                        clk,
    input  logic                        reset,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [HBM_ADDR_WIDTH-1:0]   addr,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic                        wr_en,
    input  logic                        rd_en,
    input  logic [HBM_DATA_WIDTH-1:0]   data_in,
    output logic [HBM_DATA_WIDTH-1:0]   data_out,
    output logic                        ready
);

    localparam int INDEX_WIDTH = $clog2(HBM_DEPTH);

    logic [HBM_DATA_WIDTH-1:0] hbm_mem [0:HBM_DEPTH-1];

    initial begin
        for (int i = 0; i < HBM_DEPTH; i++) begin
            hbm_mem[i] = '0;
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            data_out <= '0;
            ready    <= 1'b1;
        end else begin
            if (wr_en) begin
                hbm_mem[addr[INDEX_WIDTH-1:0]] <= data_in;
            end
            if (rd_en) begin
                data_out <= hbm_mem[addr[INDEX_WIDTH-1:0]];
            end
        end
    end

endmodule
