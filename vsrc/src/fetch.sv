`ifndef __FETCH_SV
`define __FETCH_SV

`ifdef VERILATOR
`include "include/common.sv"
`endif

module fetch import common::*;(
    input  logic       clk,
    input  logic       reset,
    output ibus_req_t  ireq,
    input  ibus_resp_t iresp,
    input  logic       step,
    output logic       fetch_ok,
    output logic       fetch_valid,
    output u64         fetch_pc,
    output u32         fetch_instr
);
    logic req_pending;
    u64   req_addr_r;
    u64   next_pc_r;

    logic resp_valid_r;
    u64   resp_pc_r;
    u32   resp_instr_r;

    always_ff @(posedge clk) begin
        if (reset) begin
            req_pending  <= 1'b0;
            req_addr_r   <= '0;
            next_pc_r    <= PCINIT;
            resp_valid_r <= 1'b0;
            resp_pc_r    <= '0;
            resp_instr_r <= '0;
        end else begin
            // Hold request address/valid until response data_ok.
            if (iresp.data_ok && req_pending) begin
                resp_valid_r <= 1'b1;
                resp_pc_r    <= req_addr_r;
                resp_instr_r <= iresp.data;
                req_pending  <= 1'b0;
            end

            if (step && resp_valid_r) begin
                resp_valid_r <= 1'b0;
                next_pc_r    <= resp_pc_r + 64'd4;
            end

            if (!req_pending && !resp_valid_r) begin
                req_pending <= 1'b1;
                req_addr_r  <= {next_pc_r[63:2], 2'b00};
            end
        end
    end

    assign ireq.valid  = reset ? 1'b0 : req_pending;
    assign ireq.addr   = reset ? '0 : req_addr_r;

    assign fetch_ok    = reset ? 1'b0 : resp_valid_r;
    assign fetch_valid = reset ? 1'b0 : resp_valid_r;
    assign fetch_pc    = reset ? '0 : resp_pc_r;
    assign fetch_instr = reset ? '0 : resp_instr_r;
endmodule

`endif
