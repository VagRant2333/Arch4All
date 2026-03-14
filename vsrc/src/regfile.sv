`ifndef __REGFILE_SV
`define __REGFILE_SV

`ifdef VERILATOR
`include "include/common.sv"
`endif

module regfile import common::*;(
    input  logic clk,
    input  logic reset,
    input  logic wen,
    input  u5    waddr,
    input  u64   wdata,
    input  u5    raddr1,
    input  u5    raddr2,
    output u64   rdata1,
    output u64   rdata2,
    output u64   regs_nxt [31:0]
);
    u64 regs [31:0];

    always_ff @(posedge clk) begin
        if (reset) begin
            for (int i = 0; i < 32; i++) begin
                regs[i] <= '0;
            end
        end else if (wen && (waddr != '0)) begin
            regs[waddr] <= wdata;
        end
    end

    always_comb begin
        for (int i = 0; i < 32; i++) begin
            regs_nxt[i] = regs[i];
        end
        regs_nxt[0] = '0;
        if (wen && (waddr != '0)) begin
            regs_nxt[waddr] = wdata;
        end
    end

    assign rdata1 = (raddr1 == '0) ? '0 : regs_nxt[raddr1];
    assign rdata2 = (raddr2 == '0) ? '0 : regs_nxt[raddr2];
endmodule

`endif
