`ifndef __EXECUTE_SV
`define __EXECUTE_SV

`ifdef VERILATOR
`include "include/common.sv"
`endif

module execute import common::*;(
    input  logic      clk,
    input  logic      reset,
    input  logic      in_valid,
    input  u64        in_pc,
    input  u32        in_instr,
    input  u5         in_rd,
    input  logic      in_regwrite,
    input  logic      in_is_trap,
    input  logic[3:0] in_alu_op,
    input  logic      in_op2_is_imm,
    input  logic      in_is_word,
    input  logic      in_is_muldiv,
    input  logic[3:0] in_muldiv_op,
    input  u64        in_op1,
    input  u64        in_op2,
    input  u64        in_imm,
    output logic      ex_valid,
    output u64        ex_pc,
    output u32        ex_instr,
    output u5         ex_rd,
    output logic      ex_regwrite,
    output u64        ex_wb_data,
    output logic      ex_is_trap,
    output u3         ex_trap_code,
    output logic      execute_ok
);
    localparam logic [3:0] ALU_ADD = 4'd0;
    localparam logic [3:0] ALU_SUB = 4'd1;
    localparam logic [3:0] ALU_AND = 4'd2;
    localparam logic [3:0] ALU_OR  = 4'd3;
    localparam logic [3:0] ALU_XOR = 4'd4;

    localparam logic [3:0] MOP_MUL   = 4'd1;
    localparam logic [3:0] MOP_DIV   = 4'd2;
    localparam logic [3:0] MOP_DIVU  = 4'd3;
    localparam logic [3:0] MOP_REM   = 4'd4;
    localparam logic [3:0] MOP_REMU  = 4'd5;
    localparam logic [3:0] MOP_MULW  = 4'd6;
    localparam logic [3:0] MOP_DIVW  = 4'd7;
    localparam logic [3:0] MOP_DIVUW = 4'd8;
    localparam logic [3:0] MOP_REMW  = 4'd9;
    localparam logic [3:0] MOP_REMUW = 4'd10;

    logic busy;
    logic mul_busy;
    logic div_busy;
    logic m_done;

    u64         hold_pc;
    u32         hold_instr;
    u5          hold_rd;
    logic       hold_regwrite;
    logic       hold_is_trap;
    u3          hold_trap_code;
    logic [3:0] hold_mop;

    u64 alu_res_comb;
    u64 m_res_final;

    u64 op2_sel;

    logic       mul_sign;
    logic [6:0] mul_cnt;
    u64         mul_mult;
    logic [127:0] mul_mcand;
    logic [127:0] mul_acc;
    logic [127:0] mul_p;

    logic       div_is_signed;
    logic       div_is_rem;
    logic       div_is_word;
    logic       div_sign_q;
    logic       div_sign_r;
    logic       div_special;
    u64         div_special_res;
    logic [6:0] div_cnt;
    u64         div_dividend_shift;
    logic [64:0] div_remainder;
    u64         div_divisor;
    u64         div_quotient;
    u64         div_uq;
    u64         div_ur;
    u64         div_q;
    u64         div_r;
    u64         div_t;

    function automatic u64 abs_u64(input u64 x);
        abs_u64 = x[63] ? (~x + 64'd1) : x;
    endfunction

    always_comb begin
        op2_sel = in_op2_is_imm ? in_imm : in_op2;
        unique case (in_alu_op)
            ALU_ADD: alu_res_comb = in_op1 + op2_sel;
            ALU_SUB: alu_res_comb = in_op1 - op2_sel;
            ALU_AND: alu_res_comb = in_op1 & op2_sel;
            ALU_OR : alu_res_comb = in_op1 | op2_sel;
            ALU_XOR: alu_res_comb = in_op1 ^ op2_sel;
            default: alu_res_comb = '0;
        endcase
    end

    always_comb begin
        ex_valid     = in_valid;
        ex_pc        = in_pc;
        ex_instr     = in_instr;
        ex_rd        = in_rd;
        ex_regwrite  = in_regwrite;
        ex_wb_data   = in_is_word ? {{32{alu_res_comb[31]}}, alu_res_comb[31:0]} : alu_res_comb;
        ex_is_trap   = in_is_trap;
        ex_trap_code = in_op1[2:0];
        execute_ok   = 1'b1;

        if (in_is_trap) begin
            ex_regwrite = 1'b0;
            ex_wb_data  = '0;
        end

        if (in_is_muldiv) begin
            if (busy) begin
                ex_valid     = m_done;
                ex_pc        = hold_pc;
                ex_instr     = hold_instr;
                ex_rd        = hold_rd;
                ex_regwrite  = hold_regwrite;
                ex_wb_data   = m_res_final;
                ex_is_trap   = hold_is_trap;
                ex_trap_code = hold_trap_code;
                execute_ok   = m_done;
            end else begin
                ex_valid    = 1'b0;
                ex_regwrite = 1'b0;
                ex_wb_data  = '0;
                execute_ok  = 1'b0;
            end
        end
    end

    always_comb begin
        m_done      = 1'b0;
        m_res_final = '0;
        mul_p       = '0;
        div_uq      = '0;
        div_ur      = '0;
        div_q       = '0;
        div_r       = '0;
        div_t       = '0;
        if (mul_busy) begin
            m_done = (mul_cnt == 7'd64);
            if (m_done) begin
                mul_p = mul_sign ? (~mul_acc + 128'd1) : mul_acc;
                if (hold_mop == MOP_MULW) begin
                    m_res_final = {{32{mul_p[31]}}, mul_p[31:0]};
                end else begin
                    m_res_final = mul_p[63:0];
                end
            end
        end else if (div_busy) begin
            m_done = div_special || (div_cnt == 7'd64);
            if (m_done) begin
                div_uq = div_quotient;
                div_ur = div_remainder[63:0];
                div_q  = div_sign_q ? (~div_uq + 64'd1) : div_uq;
                div_r  = div_sign_r ? (~div_ur + 64'd1) : div_ur;
                div_t  = div_is_rem ? div_r : div_q;
                if (div_is_word) begin
                    div_t = {{32{div_t[31]}}, div_t[31:0]};
                end
                m_res_final = div_special ? div_special_res : div_t;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            busy           <= 1'b0;
            mul_busy       <= 1'b0;
            div_busy       <= 1'b0;
            hold_pc        <= '0;
            hold_instr     <= '0;
            hold_rd        <= '0;
            hold_regwrite  <= 1'b0;
            hold_is_trap   <= 1'b0;
            hold_trap_code <= '0;
            hold_mop       <= '0;
            mul_sign       <= 1'b0;
            mul_cnt        <= '0;
            mul_mult       <= '0;
            mul_mcand      <= '0;
            mul_acc        <= '0;
            div_is_signed  <= 1'b0;
            div_is_rem     <= 1'b0;
            div_is_word    <= 1'b0;
            div_sign_q     <= 1'b0;
            div_sign_r     <= 1'b0;
            div_special    <= 1'b0;
            div_special_res<= '0;
            div_cnt        <= '0;
            div_dividend_shift <= '0;
            div_remainder  <= '0;
            div_divisor    <= '0;
            div_quotient   <= '0;
        end else begin
            if (busy) begin
                if (mul_busy) begin
                    if (mul_cnt < 7'd64) begin
                        if (mul_mult[0]) begin
                            mul_acc <= mul_acc + mul_mcand;
                        end
                        mul_mult  <= {1'b0, mul_mult[63:1]};
                        mul_mcand <= {mul_mcand[126:0], 1'b0};
                        mul_cnt   <= mul_cnt + 7'd1;
                    end else begin
                        busy     <= 1'b0;
                        mul_busy <= 1'b0;
                    end
                end else if (div_busy) begin
                    if (div_special) begin
                        busy     <= 1'b0;
                        div_busy <= 1'b0;
                    end else if (div_cnt < 7'd64) begin
                        logic [64:0] rem_shift;
                        rem_shift = {div_remainder[63:0], div_dividend_shift[63]};
                        div_dividend_shift <= {div_dividend_shift[62:0], 1'b0};
                        if (rem_shift >= {1'b0, div_divisor}) begin
                            div_remainder <= rem_shift - {1'b0, div_divisor};
                            div_quotient  <= {div_quotient[62:0], 1'b1};
                        end else begin
                            div_remainder <= rem_shift;
                            div_quotient  <= {div_quotient[62:0], 1'b0};
                        end
                        div_cnt <= div_cnt + 7'd1;
                    end else begin
                        busy     <= 1'b0;
                        div_busy <= 1'b0;
                    end
                end
            end else if (in_valid && in_is_muldiv) begin
                u64 src_a, src_b, abs_a, abs_b;
                logic signed_div, is_rem, is_word;
                logic [31:0] a32, b32;

                hold_pc        <= in_pc;
                hold_instr     <= in_instr;
                hold_rd        <= in_rd;
                hold_regwrite  <= in_regwrite;
                hold_is_trap   <= in_is_trap;
                hold_trap_code <= in_op1[2:0];
                hold_mop       <= in_muldiv_op;

                signed_div = (in_muldiv_op == MOP_DIV) || (in_muldiv_op == MOP_REM) ||
                             (in_muldiv_op == MOP_DIVW) || (in_muldiv_op == MOP_REMW);
                is_rem     = (in_muldiv_op == MOP_REM) || (in_muldiv_op == MOP_REMU) ||
                             (in_muldiv_op == MOP_REMW) || (in_muldiv_op == MOP_REMUW);
                is_word    = (in_muldiv_op == MOP_MULW) || (in_muldiv_op == MOP_DIVW) ||
                             (in_muldiv_op == MOP_DIVUW) || (in_muldiv_op == MOP_REMW) ||
                             (in_muldiv_op == MOP_REMUW);

                src_a = in_op1;
                src_b = in_op2;
                if (is_word) begin
                    a32 = in_op1[31:0];
                    b32 = in_op2[31:0];
                    if (in_muldiv_op == MOP_DIVUW || in_muldiv_op == MOP_REMUW) begin
                        src_a = {32'b0, a32};
                        src_b = {32'b0, b32};
                    end else begin
                        src_a = {{32{a32[31]}}, a32};
                        src_b = {{32{b32[31]}}, b32};
                    end
                end

                if (in_muldiv_op == MOP_MUL || in_muldiv_op == MOP_MULW) begin
                    busy     <= 1'b1;
                    mul_busy <= 1'b1;
                    div_busy <= 1'b0;
                    mul_cnt  <= '0;
                    mul_acc  <= '0;
                    abs_a    = abs_u64(src_a);
                    abs_b    = abs_u64(src_b);
                    mul_sign <= src_a[63] ^ src_b[63];
                    mul_mult <= abs_b;
                    mul_mcand<= {64'b0, abs_a};
                end else begin
                    busy          <= 1'b1;
                    mul_busy      <= 1'b0;
                    div_busy      <= 1'b1;
                    div_cnt       <= '0;
                    div_remainder <= '0;
                    div_quotient  <= '0;
                    div_is_signed <= signed_div;
                    div_is_rem    <= is_rem;
                    div_is_word   <= is_word;

                    abs_a = signed_div ? abs_u64(src_a) : src_a;
                    abs_b = signed_div ? abs_u64(src_b) : src_b;
                    div_dividend_shift <= abs_a;
                    div_divisor        <= abs_b;
                    div_sign_q         <= signed_div && (src_a[63] ^ src_b[63]);
                    div_sign_r         <= signed_div && src_a[63];

                    div_special     <= 1'b0;
                    div_special_res <= '0;
                    if (src_b == 64'd0) begin
                        div_special <= 1'b1;
                        if (is_rem) begin
                            div_special_res <= is_word ? {{32{src_a[31]}}, src_a[31:0]} : src_a;
                        end else begin
                            div_special_res <= 64'hffff_ffff_ffff_ffff;
                        end
                    end else if (signed_div && (src_a == 64'h8000_0000_0000_0000) && (src_b == 64'hffff_ffff_ffff_ffff)) begin
                        div_special <= 1'b1;
                        if (is_rem) begin
                            div_special_res <= 64'd0;
                        end else begin
                            div_special_res <= src_a;
                        end
                    end else if (signed_div && is_word &&
                                 (src_a == 64'hffff_ffff_8000_0000) &&
                                 (src_b == 64'hffff_ffff_ffff_ffff)) begin
                        div_special <= 1'b1;
                        if (is_rem) begin
                            div_special_res <= 64'd0;
                        end else begin
                            div_special_res <= 64'hffff_ffff_8000_0000;
                        end
                    end
                end
            end
        end
    end
endmodule

`endif
