`ifndef __WRITEBACK_SV
`define __WRITEBACK_SV

`ifdef VERILATOR
`include "include/common.sv"
`endif

module writeback import common::*;(
    input  logic step,
    input  logic wb_valid,
    input  u64   wb_pc,
    input  u32   wb_instr,
    input  u5    wb_rd,
    input  logic wb_regwrite,
    input  u64   wb_data,
    input  logic wb_is_trap,
    input  u3    wb_trap_code,
    output logic rf_wen,
    output u5    rf_waddr,
    output u64   rf_wdata,
    output logic commit_valid,
    output u64   commit_pc,
    output u32   commit_instr,
    output logic commit_wen,
    output u5    commit_wdest,
    output u64   commit_wdata,
    output logic trap_valid,
    output u3    trap_code,
    output u64   trap_pc,
    output logic writeback_ok
);
    logic retire_valid;

    always_comb begin
        retire_valid = step && wb_valid;

        rf_wen       = retire_valid && wb_regwrite && (wb_rd != '0);
        rf_waddr     = wb_rd;
        rf_wdata     = wb_data;

        commit_valid = retire_valid;
        commit_pc    = wb_pc;
        commit_instr = wb_instr;
        commit_wen   = rf_wen;
        commit_wdest = wb_rd;
        commit_wdata = wb_data;

        trap_valid   = retire_valid && wb_is_trap;
        trap_code    = wb_trap_code;
        trap_pc      = wb_pc;

        writeback_ok = 1'b1;
    end
endmodule

`endif
