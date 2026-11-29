module dma_controller #(
    parameter int HBM_ADDR_WIDTH  = 32,
    parameter int HBM_DATA_WIDTH  = 256,
    parameter int SRAM_ADDR_WIDTH = 16,
    parameter int SRAM_DATA_WIDTH = 32
)(
    input  logic                           clk,
    input  logic                           reset,

    // From main FSM
    input  logic                           dma_start,
    input  logic                           dma_dir,        // 0 = load (HBM->SRAM), 1 = store (SRAM->HBM)
    input  logic [HBM_ADDR_WIDTH-1:0]      hbm_addr,
    input  logic [SRAM_ADDR_WIDTH-1:0]     sram_base_addr,
    output logic                           dma_done,

    // HBM side
    output logic [HBM_ADDR_WIDTH-1:0]      hbm_addr_out,
    output logic                           hbm_wr_en,
    output logic                           hbm_rd_en,
    output logic [HBM_DATA_WIDTH-1:0]      hbm_data_in,    // DMA -> HBM (store)
    input  logic [HBM_DATA_WIDTH-1:0]      hbm_data_out,   // HBM -> DMA (load)
    input  logic                           hbm_ready,

    // SRAM side
    output logic [SRAM_ADDR_WIDTH-1:0]     sram_addr,
    output logic                           sram_wr_en,
    output logic                           sram_rd_en,
    output logic [SRAM_DATA_WIDTH-1:0]     sram_data_in,   // DMA -> SRAM (load)
    input  logic [SRAM_DATA_WIDTH-1:0]     sram_data_out   // SRAM -> DMA (store)
);

    localparam int BEATS      = HBM_DATA_WIDTH / SRAM_DATA_WIDTH;  // 8
    localparam int BEAT_WIDTH = $clog2(BEATS);

    typedef enum logic [3:0] {
        S_IDLE,
        S_LOAD_REQ,
        S_LOAD_WAIT,
        S_LOAD_XFER,
        S_STORE_READ_REQ,
        S_STORE_READ_CAP,
        S_STORE_WRITE_REQ,
        S_STORE_WRITE_WAIT,
        S_DONE
    } state_t;

    state_t state, next_state;

    logic [BEAT_WIDTH-1:0]     beat;
    logic [HBM_DATA_WIDTH-1:0] load_buf;    // holds the 256-bit word pulled from HBM
    logic [HBM_DATA_WIDTH-1:0] store_buf;   // accumulates 8x32-bit words before writing to HBM


    // State register
    always_ff @(posedge clk) begin
        if (reset) state <= S_IDLE;
        else       state <= next_state;
    end


    // Next-state logic
    always_comb begin
        next_state = state;
        case (state)
            S_IDLE:             if (dma_start) next_state = dma_dir ? S_STORE_READ_REQ : S_LOAD_REQ;

            S_LOAD_REQ:         next_state = S_LOAD_WAIT;
            S_LOAD_WAIT:        if (hbm_ready) next_state = S_LOAD_XFER;
            S_LOAD_XFER:        if (beat == BEATS-1) next_state = S_DONE;

            S_STORE_READ_REQ:   next_state = S_STORE_READ_CAP;
            S_STORE_READ_CAP:   next_state = (beat == BEATS-1) ? S_STORE_WRITE_REQ : S_STORE_READ_REQ;

            S_STORE_WRITE_REQ:  next_state = S_STORE_WRITE_WAIT;
            S_STORE_WRITE_WAIT: if (hbm_ready) next_state = S_DONE;

            S_DONE:             next_state = S_IDLE;
            default:             next_state = S_IDLE;
        endcase
    end


    // Beat counter — zeroed while idle, increments once per beat
    // during the two states that actually step through 8 sub-words
    always_ff @(posedge clk) begin
        if (reset) begin
            beat <= '0;
        end else begin
            case (state)
                S_IDLE:            beat <= '0;
                S_LOAD_XFER:       beat <= beat + 1'b1;
                S_STORE_READ_CAP:  beat <= beat + 1'b1;
                default: ;         // hold otherwise
            endcase
        end
    end

    // Data registers
    always_ff @(posedge clk) begin
        if (reset) begin
            load_buf  <= '0;
            store_buf <= '0;
        end else begin
            if (state == S_LOAD_WAIT && hbm_ready) begin
                load_buf <= hbm_data_out;    // latch the whole 256-bit word once
            end
            if (state == S_STORE_READ_CAP) begin
                store_buf[beat*SRAM_DATA_WIDTH +: SRAM_DATA_WIDTH] <= sram_data_out;
            end
        end
    end


    // Output logic
    always_comb begin
        hbm_addr_out = hbm_addr;
        hbm_wr_en    = 1'b0;
        hbm_rd_en    = 1'b0;
        hbm_data_in  = store_buf;
        sram_addr    = sram_base_addr + beat;
        sram_wr_en   = 1'b0;
        sram_rd_en   = 1'b0;
        sram_data_in = load_buf[beat*SRAM_DATA_WIDTH +: SRAM_DATA_WIDTH];
        dma_done     = 1'b0;

        case (state)
            S_LOAD_REQ:         hbm_rd_en  = 1'b1;
            S_LOAD_XFER:        sram_wr_en = 1'b1;
            S_STORE_READ_REQ:   sram_rd_en = 1'b1;
            S_STORE_WRITE_REQ:  hbm_wr_en  = 1'b1;
            S_DONE:             dma_done   = 1'b1;
            default: ;
        endcase
    end

endmodule