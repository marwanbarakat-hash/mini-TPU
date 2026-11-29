module tpu_control_fsm #(
    parameter int REG_WIDTH   = 32,
    parameter int NUM_REGS    = 32,
    parameter int IMEM_DEPTH  = 256,
    parameter int SRAM_ADDR_WIDTH = 16,
    parameter int HBM_ADDR_WIDTH  = 32
)(
    input  logic clk,
    input  logic reset,

    // Direct SRAM access path (shares the SRAM bus with the DMA
    // controller; arbitration between the two is a TODO at the
    // top-level integration, not handled in this module)
    output logic [SRAM_ADDR_WIDTH-1:0] sram_addr,
    output logic                       sram_wr_en,
    output logic                       sram_rd_en,
    output logic [REG_WIDTH-1:0]       sram_data_in,
    input  logic [REG_WIDTH-1:0]       sram_data_out,

    // DMA controller interface
    output logic                       dma_start,
    output logic                       dma_dir,
    output logic [HBM_ADDR_WIDTH-1:0]  dma_hbm_addr,
    output logic [SRAM_ADDR_WIDTH-1:0] dma_sram_base_addr,
    input  logic                       dma_done,

    //MXU / compute interface
    output logic                       load_wgt,
    output logic [SRAM_ADDR_WIDTH-1:0] wgt_sram_addr,
    output logic                       matmul_start,
    output logic [SRAM_ADDR_WIDTH-1:0] matmul_act_addr,
    input  logic                       mxu_done,       // placeholder: MXU not built yet
    output logic                       acc_clear,

    //VPU interface
    output logic [3:0]                 vpu_mode,
    output logic                       vpu_en,

    //Status
    output logic                       halted
);


    // Instruction memory (simulation placeholder — load via $readmemh)
    logic [31:0] imem [0:IMEM_DEPTH-1];
    // initial $readmemh("program.hex", imem);

    // Register file — x0 hardwired to zero, matching RISC-V convention
    logic [REG_WIDTH-1:0] regfile [0:NUM_REGS-1];

    function automatic logic [REG_WIDTH-1:0] reg_read(input logic [4:0] idx);
        reg_read = (idx == 5'd0) ? '0 : regfile[idx];
    endfunction

    // Opcode constants
    localparam logic [6:0] OP_MEMCTL = 7'b0001011;
    localparam logic [6:0] OP_DMACMP = 7'b0101011;
    localparam logic [6:0] OP_LI     = 7'b1011011;
    localparam logic [6:0] OP_JAL    = 7'b1111011;
    localparam logic [6:0] OP_NOP    = 7'b0000000;

    localparam logic [2:0] F3_LW = 3'b000, F3_SW = 3'b001, F3_BEQ = 3'b010,
                            F3_BNE = 3'b011, F3_HALT = 3'b111;
    localparam logic [2:0] F3_DMA_LD = 3'b000, F3_DMA_ST = 3'b001, F3_LD_WGT = 3'b010,
                            F3_MATMUL = 3'b011, F3_VPU_CFG = 3'b100, F3_ACC_CLR = 3'b101,
                            F3_WAIT_DMA = 3'b110, F3_WAIT_MXU = 3'b111;

    // Fetch / decode registers
    logic [31:0] pc, pc_next;
    logic [31:0] instr;

    logic [6:0]  opcode;
    logic [2:0]  funct3;
    logic [4:0]  rd, rs1, rs2;
    logic [11:0] imm_i, imm_s;
    logic [19:0] imm_big;

    assign opcode  = instr[6:0];
    assign funct3  = instr[14:12];
    assign rd      = instr[11:7];
    assign rs1     = instr[19:15];
    assign rs2     = instr[24:20];
    assign imm_i   = instr[31:20];
    assign imm_s   = {instr[31:25], instr[11:7]};
    assign imm_big = instr[31:12];

    logic signed [31:0] imm_i_sext, imm_s_sext, imm_big_sext;
    assign imm_i_sext   = {{20{imm_i[11]}}, imm_i};
    assign imm_s_sext   = {{20{imm_s[11]}}, imm_s};
    assign imm_big_sext = {{12{imm_big[19]}}, imm_big};

    // Sticky done-flags: dma_done/mxu_done are one-cycle pulses, but the
    // program may do other work between issuing DMA_LD and reaching the
    // matching WAIT_DMA, so the pulse must be latched, not just sampled.
    logic dma_done_sticky, mxu_done_sticky;


    // FSM states
    typedef enum logic [2:0] {
        S_RESET, S_FETCH, S_DECODE, S_EXECUTE, S_MEM_WAIT, S_HALT
    } state_t;
    state_t state, next_state;

    logic is_wgt_load;   // distinguishes LD_WGT from LW during S_MEM_WAIT


    // Sticky done-flag capture
    always_ff @(posedge clk) begin
        if (reset) begin
            dma_done_sticky <= 1'b0;
            mxu_done_sticky <= 1'b0;
        end else begin
            if (dma_done) dma_done_sticky <= 1'b1;
            else if (state == S_EXECUTE && opcode == OP_DMACMP && funct3 == F3_WAIT_DMA && dma_done_sticky)
                dma_done_sticky <= 1'b0;   // consumed by WAIT_DMA

            if (mxu_done) mxu_done_sticky <= 1'b1;
            else if (state == S_EXECUTE && opcode == OP_DMACMP && funct3 == F3_WAIT_MXU && mxu_done_sticky)
                mxu_done_sticky <= 1'b0;   // consumed by WAIT_MXU
        end
    end


    // State register
    always_ff @(posedge clk) begin
        if (reset) state <= S_RESET;
        else       state <= next_state;
    end

    // Next-state logic
    always_comb begin
        next_state = state;
        case (state)
            S_RESET:   next_state = S_FETCH;
            S_FETCH:   next_state = S_DECODE;
            S_DECODE:  next_state = S_EXECUTE;

            S_EXECUTE: begin
                if (opcode == OP_MEMCTL && funct3 == F3_LW)
                    next_state = S_MEM_WAIT;
                else if (opcode == OP_DMACMP && funct3 == F3_LD_WGT)
                    next_state = S_MEM_WAIT;
                else if (opcode == OP_MEMCTL && funct3 == F3_HALT)
                    next_state = S_HALT;
                else if (opcode == OP_DMACMP && funct3 == F3_WAIT_DMA && !dma_done_sticky)
                    next_state = S_EXECUTE;   // keep stalling until the sticky flag sets
                else if (opcode == OP_DMACMP && funct3 == F3_WAIT_MXU && !mxu_done_sticky)
                    next_state = S_EXECUTE;   // keep stalling
                else
                    next_state = S_FETCH;
            end

            S_MEM_WAIT: next_state = S_FETCH;   // one extra cycle for the registered SRAM read
            S_HALT:     next_state = S_HALT;
            default:    next_state = S_RESET;
        endcase
    end

    // PC update
    logic branch_taken;
    assign branch_taken = (opcode == OP_MEMCTL && funct3 == F3_BEQ && reg_read(rs1) == reg_read(rs2))
                        || (opcode == OP_MEMCTL && funct3 == F3_BNE && reg_read(rs1) != reg_read(rs2));

    always_ff @(posedge clk) begin
        if (reset) begin
            pc <= '0;
        end else if (state == S_FETCH) begin
            instr <= imem[pc];   // fetch this cycle's instruction
        end else if (state == S_EXECUTE) begin
            if (opcode == OP_JAL)
                pc <= pc + imm_big_sext;
            else if (branch_taken)
                pc <= pc + imm_i_sext;
            else if (next_state == S_FETCH)   // ordinary sequential advance
                pc <= pc + 1'b1;
        end
    end


    // Register writeback
    always_ff @(posedge clk) begin
        if (!reset && rd != 5'd0) begin
            if (state == S_EXECUTE && opcode == OP_LI)
                regfile[rd] <= imm_big_sext;
            else if (state == S_EXECUTE && opcode == OP_JAL)
                regfile[rd] <= pc + 1'b1;          // return address
            else if (state == S_MEM_WAIT && !is_wgt_load)
                regfile[rd] <= sram_data_out;      // LW result, one cycle after the read issued
        end
    end

    always_ff @(posedge clk) begin
        if (state == S_EXECUTE)
            is_wgt_load <= (opcode == OP_DMACMP && funct3 == F3_LD_WGT);
    end


    // Output / control signal logic
    always_comb begin
        sram_addr      = '0;
        sram_wr_en     = 1'b0;
        sram_rd_en     = 1'b0;
        sram_data_in   = '0;

        dma_start      = 1'b0;
        dma_dir        = 1'b0;
        dma_hbm_addr   = reg_read(rs1);
        dma_sram_base_addr = reg_read(rs2);

        load_wgt       = 1'b0;
        wgt_sram_addr  = reg_read(rs1);
        matmul_start   = 1'b0;
        matmul_act_addr = reg_read(rs1);
        acc_clear      = 1'b0;

        vpu_mode       = imm_i_sext[3:0];
        vpu_en         = imm_i_sext[4];

        halted         = (state == S_HALT);

        case (state)
            S_EXECUTE: begin
                case (opcode)
                    OP_MEMCTL: begin
                        case (funct3)
                            F3_LW: begin
                                sram_addr = reg_read(rs1) + imm_i_sext[SRAM_ADDR_WIDTH-1:0];
                                sram_rd_en = 1'b1;
                            end
                            F3_SW: begin
                                sram_addr    = reg_read(rs1) + imm_s_sext[SRAM_ADDR_WIDTH-1:0];
                                sram_data_in = reg_read(rs2);
                                sram_wr_en   = 1'b1;
                            end
                            default: ;
                        endcase
                    end

                    OP_DMACMP: begin
                        case (funct3)
                            F3_DMA_LD: begin dma_start = 1'b1; dma_dir = 1'b0; end
                            F3_DMA_ST: begin dma_start = 1'b1; dma_dir = 1'b1; end
                            F3_LD_WGT: begin
                                sram_addr  = reg_read(rs1)[SRAM_ADDR_WIDTH-1:0];
                                sram_rd_en = 1'b1;
                            end
                            F3_MATMUL:  matmul_start = 1'b1;
                            F3_ACC_CLR: acc_clear    = 1'b1;
                            default: ;
                        endcase
                    end
                    default: ;
                endcase
            end
            default: ;
        endcase
    end

endmodule