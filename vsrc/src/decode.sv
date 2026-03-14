`ifndef __DECODE_SV
`define __DECODE_SV

`ifdef VERILATOR
`include "include/common.sv"
`endif

module decode import common::*;(
    input  u32       instr,
    output u5        rs1,
    output u5        rs2,
    output u5        rd,
    output u64       imm,
    output logic[3:0] alu_op,
    output logic     op2_is_imm,
    output logic     is_word,
    output logic     is_muldiv,
    output logic[3:0] muldiv_op,
    output logic     regwrite,
    output logic     is_trap,
    output logic     decode_ok
);
    localparam logic [6:0] OPCODE_OP_IMM    = 7'b0010011;
    localparam logic [6:0] OPCODE_OP        = 7'b0110011;
    localparam logic [6:0] OPCODE_OP_IMM_32 = 7'b0011011;
    localparam logic [6:0] OPCODE_OP_32     = 7'b0111011;
    localparam logic [6:0] OPCODE_CUSTOM_0  = 7'b1101011;

    localparam logic [3:0] ALU_ADD = 4'd0;
    localparam logic [3:0] ALU_SUB = 4'd1;
    localparam logic [3:0] ALU_AND = 4'd2;
    localparam logic [3:0] ALU_OR  = 4'd3;
    localparam logic [3:0] ALU_XOR = 4'd4;

    logic [6:0] opcode;
    logic [2:0] funct3;
    logic [6:0] funct7;

    assign opcode = instr[6:0];
    assign funct3 = instr[14:12];
    assign funct7 = instr[31:25];

    assign rs1 = instr[19:15];
    assign rs2 = instr[24:20];
    assign rd  = instr[11:7];
    assign imm = {{52{instr[31]}}, instr[31:20]};
    assign decode_ok = 1'b1;

    always_comb begin
        alu_op     = ALU_ADD;
        op2_is_imm = 1'b0;
        is_word    = 1'b0;
        is_muldiv  = 1'b0;
        muldiv_op  = '0;
        regwrite   = 1'b0;
        is_trap    = 1'b0;

        unique case (opcode)
            OPCODE_OP_IMM: begin
                op2_is_imm = 1'b1;
                regwrite   = 1'b1;
                unique case (funct3)
                    3'b000: alu_op = ALU_ADD; // addi
                    3'b100: alu_op = ALU_XOR; // xori
                    3'b110: alu_op = ALU_OR;  // ori
                    3'b111: alu_op = ALU_AND; // andi
                    default: regwrite = 1'b0;
                endcase
            end
            OPCODE_OP: begin
                regwrite = 1'b1;
                if (funct7 == 7'b0000001) begin
                    is_muldiv = 1'b1;
                    unique case (funct3)
                        3'b000: muldiv_op = 4'd1; // mul
                        3'b100: muldiv_op = 4'd2; // div
                        3'b101: muldiv_op = 4'd3; // divu
                        3'b110: muldiv_op = 4'd4; // rem
                        3'b111: muldiv_op = 4'd5; // remu
                        default: begin
                            muldiv_op = '0;
                            regwrite  = 1'b0;
                        end
                    endcase
                end else begin
                    unique case (funct3)
                        3'b000: begin
                            if (funct7 == 7'b0000000) begin
                                alu_op = ALU_ADD; // add
                            end else if (funct7 == 7'b0100000) begin
                                alu_op = ALU_SUB; // sub
                            end else begin
                                regwrite = 1'b0;
                            end
                        end
                        3'b111: alu_op = ALU_AND; // and
                        3'b110: alu_op = ALU_OR;  // or
                        3'b100: alu_op = ALU_XOR; // xor
                        default: regwrite = 1'b0;
                    endcase
                end
            end
            OPCODE_OP_IMM_32: begin
                if (funct3 == 3'b000) begin
                    op2_is_imm = 1'b1;
                    is_word    = 1'b1;
                    regwrite   = 1'b1; // addiw
                    alu_op     = ALU_ADD;
                end
            end
            OPCODE_OP_32: begin
                regwrite = 1'b1;
                if (funct7 == 7'b0000001) begin
                    is_muldiv = 1'b1;
                    unique case (funct3)
                        3'b000: muldiv_op = 4'd6; // mulw
                        3'b100: muldiv_op = 4'd7; // divw
                        3'b101: muldiv_op = 4'd8; // divuw
                        3'b110: muldiv_op = 4'd9; // remw
                        3'b111: muldiv_op = 4'd10; // remuw
                        default: begin
                            muldiv_op = '0;
                            regwrite  = 1'b0;
                        end
                    endcase
                end else if (funct3 == 3'b000) begin
                    is_word = 1'b1;
                    if (funct7 == 7'b0000000) begin
                        alu_op = ALU_ADD; // addw
                    end else if (funct7 == 7'b0100000) begin
                        alu_op = ALU_SUB; // subw
                    end else begin
                        regwrite = 1'b0;
                    end
                end else begin
                    regwrite = 1'b0;
                end
            end
            OPCODE_CUSTOM_0: begin
                // Trap instruction used by the lab's test binaries.
                if (instr == 32'h0005_006b) begin
                    is_trap  = 1'b1;
                    regwrite = 1'b0;
                end
            end
            default: begin
            end
        endcase
    end
endmodule

`endif
