module mxu_4x4 #(
    parameter int GRID      = 4,
    parameter int ACT_WIDTH = 8,
    parameter int ACC_WIDTH = 32
)(
    input  logic                       clk,
    input  logic                       reset,

    // Weight loading — one column at a time, column selected explicitly
    input  logic                       load_wgt,
    input  logic [1:0]                 wgt_col,        // which column this cycle's wgt_vec targets
    input  logic [GRID*ACT_WIDTH-1:0]  wgt_vec,        // 4 rows' worth of 8-bit weights for that column

    // Activations in, from the skew buffer
    input  logic [GRID*ACT_WIDTH-1:0]  staggered_act,

    // Partial sums out, one 32-bit accumulator per column
    output logic [GRID*ACC_WIDTH-1:0]  acc_south
);

    // act_grid[row][col]: activation flowing east, between PE(row,col-1) and PE(row,col)
    // acc_grid[row][col]: partial sum flowing south, between PE(row-1,col) and PE(row,col)
    logic signed [ACT_WIDTH-1:0] act_grid [0:GRID-1][0:GRID];
    logic signed [ACC_WIDTH-1:0] acc_grid [0:GRID][0:GRID-1];

    genvar r, c;
    generate
        for (r = 0; r < GRID; r++) begin : act_in_gen
            assign act_grid[r][0] = staggered_act[r*ACT_WIDTH +: ACT_WIDTH];   // west edge, fed by skew buffer
        end
        for (c = 0; c < GRID; c++) begin : acc_in_gen
            assign acc_grid[0][c] = '0;   // north edge, every column starts accumulation at zero
        end

        for (r = 0; r < GRID; r++) begin : pe_row
            for (c = 0; c < GRID; c++) begin : pe_col
                pe #(
                    .ACT_WIDTH(ACT_WIDTH),
                    .ACC_WIDTH(ACC_WIDTH)
                ) u_pe (
                    .clk      (clk),
                    .reset    (reset),
                    .load_wgt (load_wgt && (wgt_col == c)),
                    .wgt_in   (wgt_vec[r*ACT_WIDTH +: ACT_WIDTH]),
                    .act_in   (act_grid[r][c]),
                    .acc_in   (acc_grid[r][c]),
                    .act_out  (act_grid[r][c+1]),
                    .acc_out  (acc_grid[r+1][c])
                );
            end
        end

        for (c = 0; c < GRID; c++) begin : acc_out_gen
            assign acc_south[c*ACC_WIDTH +: ACC_WIDTH] = acc_grid[GRID][c];
        end
    endgenerate

endmodule