`ifndef __MEM_SV
`define __MEM_SV

`ifdef VERILATOR
`include "include/common.sv"
`endif

module mem import common::*;(
    input  logic in_valid,
    input  u64   in_pc,
    input  u32   in_instr,
    input  u5    in_rd,
    input  logic in_regwrite,
    input  u64   in_wb_data,
    input  logic in_is_trap,
    input  u3    in_trap_code,
    output logic out_valid,
    output u64   out_pc,
    output u32   out_instr,
    output u5    out_rd,
    output logic out_regwrite,
    output u64   out_wb_data,
    output logic out_is_trap,
    output u3    out_trap_code,
    output logic mem_ok
);
    assign out_valid     = in_valid;
    assign out_pc        = in_pc;
    assign out_instr     = in_instr;
    assign out_rd        = in_rd;
    assign out_regwrite  = in_regwrite;
    assign out_wb_data   = in_wb_data;
    assign out_is_trap   = in_is_trap;
    assign out_trap_code = in_trap_code;
    assign mem_ok        = 1'b1;
endmodule

`endif
