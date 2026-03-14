`ifndef __CORE_SV
`define __CORE_SV

`ifdef VERILATOR
`include "include/common.sv"
`include "src/fetch.sv"
`include "src/decode.sv"
`include "src/regfile.sv"
`include "src/execute.sv"
`include "src/mem.sv"
`include "src/writeback.sv"
`endif

module core import common::*;(
	input  logic       clk, reset,
	output ibus_req_t  ireq,
	input  ibus_resp_t iresp,
	output dbus_req_t  dreq,
	input  dbus_resp_t dresp,
	input  logic       trint, swint, exint
);
	typedef struct packed {
		logic valid;
		u64   pc;
		u32   instr;
	} reg_if_id_t;

	typedef struct packed {
		logic      valid;
		u64        pc;
		u32        instr;
		u5         rs1;
		u5         rs2;
		u5         rd;
		u64        rs1_val;
		u64        rs2_val;
		u64        imm;
		logic[3:0] alu_op;
		logic      op2_is_imm;
		logic      is_word;
		logic      is_muldiv;
		logic[3:0] muldiv_op;
		logic      regwrite;
		logic      is_trap;
	} reg_id_ex_t;

	typedef struct packed {
		logic valid;
		u64   pc;
		u32   instr;
		u5    rd;
		u64   wb_data;
		logic regwrite;
		logic is_trap;
		u3    trap_code;
	} reg_ex_mem_t;

	typedef reg_ex_mem_t reg_mem_wb_t;

	reg_if_id_t  if_id_r, if_id_n;
	reg_id_ex_t  id_ex_r, id_ex_n;
	reg_ex_mem_t ex_mem_r, ex_mem_n;
	reg_mem_wb_t mem_wb_r, mem_wb_n;

	logic fetch_ok, fetch_valid;
	u64   fetch_pc;
	u32   fetch_instr;

	u5         dec_rs1, dec_rs2, dec_rd;
	u64        dec_imm;
	logic[3:0] dec_alu_op;
	logic      dec_op2_is_imm, dec_is_word, dec_is_muldiv, dec_regwrite, dec_is_trap, decode_ok;
	logic[3:0] dec_muldiv_op;

	u64 rf_rdata1, rf_rdata2;
	u64 rf_regs_nxt [31:0];

	u64 ex_fwd_op1, ex_fwd_op2;
	logic execute_ok, mem_ok, writeback_ok;

	logic rf_wen;
	u5    rf_waddr;
	u64   rf_wdata;

	logic wb_commit_valid;
	u64   wb_commit_pc;
	u32   wb_commit_instr;
	logic wb_commit_wen;
	u5    wb_commit_wdest;
	u64   wb_commit_wdata;
	logic wb_trap_valid;
	u3    wb_trap_code;
	u64   wb_trap_pc;

	u64 cycle_cnt_r, instr_cnt_r;
	u64 trap_cycle_cnt, trap_instr_cnt;

	logic step;

	assign dreq = '0;

	fetch u_fetch(
		.clk        (clk),
		.reset      (reset),
		.ireq       (ireq),
		.iresp      (iresp),
		.step       (step),
		.fetch_ok   (fetch_ok),
		.fetch_valid(fetch_valid),
		.fetch_pc   (fetch_pc),
		.fetch_instr(fetch_instr)
	);

	decode u_decode(
		.instr      (if_id_r.valid ? if_id_r.instr : 32'b0),
		.rs1        (dec_rs1),
		.rs2        (dec_rs2),
		.rd         (dec_rd),
		.imm        (dec_imm),
		.alu_op     (dec_alu_op),
		.op2_is_imm (dec_op2_is_imm),
		.is_word    (dec_is_word),
		.is_muldiv  (dec_is_muldiv),
		.muldiv_op  (dec_muldiv_op),
		.regwrite   (dec_regwrite),
		.is_trap    (dec_is_trap),
		.decode_ok  (decode_ok)
	);

	regfile u_regfile(
		.clk        (clk),
		.reset      (reset),
		.wen        (rf_wen),
		.waddr      (rf_waddr),
		.wdata      (rf_wdata),
		.raddr1     (dec_rs1),
		.raddr2     (dec_rs2),
		.rdata1     (rf_rdata1),
		.rdata2     (rf_rdata2),
		.regs_nxt   (rf_regs_nxt)
	);

	always_comb begin
		if_id_n.valid = fetch_valid;
		if_id_n.pc    = fetch_pc;
		if_id_n.instr = fetch_instr;

		id_ex_n       = '0;
		id_ex_n.valid = if_id_r.valid;
		id_ex_n.pc    = if_id_r.pc;
		id_ex_n.instr = if_id_r.instr;
		id_ex_n.rs1   = dec_rs1;
		id_ex_n.rs2   = dec_rs2;
		id_ex_n.rd    = dec_rd;
		id_ex_n.rs1_val = rf_rdata1;
		id_ex_n.rs2_val = rf_rdata2;
		id_ex_n.imm      = dec_imm;
		id_ex_n.alu_op   = dec_alu_op;
		id_ex_n.op2_is_imm = dec_op2_is_imm;
		id_ex_n.is_word    = dec_is_word;
		id_ex_n.is_muldiv  = dec_is_muldiv;
		id_ex_n.muldiv_op  = dec_muldiv_op;
		id_ex_n.regwrite   = dec_regwrite;
		id_ex_n.is_trap    = dec_is_trap;
	end

	// EX forwarding: prefer EX/MEM, then MEM/WB.
	always_comb begin
		ex_fwd_op1 = id_ex_r.rs1_val;
		if ((id_ex_r.rs1 != '0) && ex_mem_r.valid && ex_mem_r.regwrite && (ex_mem_r.rd == id_ex_r.rs1)) begin
			ex_fwd_op1 = ex_mem_r.wb_data;
		end else if ((id_ex_r.rs1 != '0) && mem_wb_r.valid && mem_wb_r.regwrite && (mem_wb_r.rd == id_ex_r.rs1)) begin
			ex_fwd_op1 = mem_wb_r.wb_data;
		end

		ex_fwd_op2 = id_ex_r.rs2_val;
		if ((id_ex_r.rs2 != '0) && ex_mem_r.valid && ex_mem_r.regwrite && (ex_mem_r.rd == id_ex_r.rs2)) begin
			ex_fwd_op2 = ex_mem_r.wb_data;
		end else if ((id_ex_r.rs2 != '0) && mem_wb_r.valid && mem_wb_r.regwrite && (mem_wb_r.rd == id_ex_r.rs2)) begin
			ex_fwd_op2 = mem_wb_r.wb_data;
		end
	end

	execute u_execute(
		.clk         (clk),
		.reset       (reset),
		.in_valid    (id_ex_r.valid),
		.in_pc       (id_ex_r.pc),
		.in_instr    (id_ex_r.instr),
		.in_rd       (id_ex_r.rd),
		.in_regwrite (id_ex_r.regwrite),
		.in_is_trap  (id_ex_r.is_trap),
		.in_alu_op   (id_ex_r.alu_op),
		.in_op2_is_imm(id_ex_r.op2_is_imm),
		.in_is_word  (id_ex_r.is_word),
		.in_is_muldiv(id_ex_r.is_muldiv),
		.in_muldiv_op(id_ex_r.muldiv_op),
		.in_op1      (ex_fwd_op1),
		.in_op2      (ex_fwd_op2),
		.in_imm      (id_ex_r.imm),
		.ex_valid    (ex_mem_n.valid),
		.ex_pc       (ex_mem_n.pc),
		.ex_instr    (ex_mem_n.instr),
		.ex_rd       (ex_mem_n.rd),
		.ex_regwrite (ex_mem_n.regwrite),
		.ex_wb_data  (ex_mem_n.wb_data),
		.ex_is_trap  (ex_mem_n.is_trap),
		.ex_trap_code(ex_mem_n.trap_code),
		.execute_ok  (execute_ok)
	);

	mem u_mem(
		.in_valid    (ex_mem_r.valid),
		.in_pc       (ex_mem_r.pc),
		.in_instr    (ex_mem_r.instr),
		.in_rd       (ex_mem_r.rd),
		.in_regwrite (ex_mem_r.regwrite),
		.in_wb_data  (ex_mem_r.wb_data),
		.in_is_trap  (ex_mem_r.is_trap),
		.in_trap_code(ex_mem_r.trap_code),
		.out_valid   (mem_wb_n.valid),
		.out_pc      (mem_wb_n.pc),
		.out_instr   (mem_wb_n.instr),
		.out_rd      (mem_wb_n.rd),
		.out_regwrite(mem_wb_n.regwrite),
		.out_wb_data (mem_wb_n.wb_data),
		.out_is_trap (mem_wb_n.is_trap),
		.out_trap_code(mem_wb_n.trap_code),
		.mem_ok      (mem_ok)
	);

	assign step = fetch_ok & decode_ok & execute_ok & mem_ok & writeback_ok;

	writeback u_writeback(
		.step        (step),
		.wb_valid    (mem_wb_r.valid),
		.wb_pc       (mem_wb_r.pc),
		.wb_instr    (mem_wb_r.instr),
		.wb_rd       (mem_wb_r.rd),
		.wb_regwrite (mem_wb_r.regwrite),
		.wb_data     (mem_wb_r.wb_data),
		.wb_is_trap  (mem_wb_r.is_trap),
		.wb_trap_code(mem_wb_r.trap_code),
		.rf_wen      (rf_wen),
		.rf_waddr    (rf_waddr),
		.rf_wdata    (rf_wdata),
		.commit_valid(wb_commit_valid),
		.commit_pc   (wb_commit_pc),
		.commit_instr(wb_commit_instr),
		.commit_wen  (wb_commit_wen),
		.commit_wdest(wb_commit_wdest),
		.commit_wdata(wb_commit_wdata),
		.trap_valid  (wb_trap_valid),
		.trap_code   (wb_trap_code),
		.trap_pc     (wb_trap_pc),
		.writeback_ok(writeback_ok)
	);

	always_ff @(posedge clk) begin
		if (reset) begin
			if_id_r  <= '0;
			id_ex_r  <= '0;
			ex_mem_r <= '0;
			mem_wb_r <= '0;
		end else if (step) begin
			if_id_r  <= if_id_n;
			id_ex_r  <= id_ex_n;
			ex_mem_r <= ex_mem_n;
			mem_wb_r <= mem_wb_n;
		end
	end

	always_ff @(posedge clk) begin
		if (reset) begin
			cycle_cnt_r <= '0;
			instr_cnt_r <= '0;
		end else begin
			cycle_cnt_r <= cycle_cnt_r + 64'd1;
			if (wb_commit_valid) begin
				instr_cnt_r <= instr_cnt_r + 64'd1;
			end
		end
	end

	assign trap_cycle_cnt = cycle_cnt_r + 64'd1;
	assign trap_instr_cnt = instr_cnt_r + (wb_commit_valid ? 64'd1 : 64'd0);

	`UNUSED_OK({dresp, trint, swint, exint});

`ifdef VERILATOR
	DifftestInstrCommit DifftestInstrCommit(
		.clock              (clk),
		.coreid             (0),
		.index              (0),
		.valid              (wb_commit_valid),
		.pc                 (wb_commit_pc),
		.instr              (wb_commit_instr),
		.skip               (0),
		.isRVC              (0),
		.scFailed           (0),
		.wen                (wb_commit_wen),
		.wdest              ({3'b0, wb_commit_wdest}),
		.wdata              (wb_commit_wdata)
	);

	DifftestArchIntRegState DifftestArchIntRegState (
		.clock              (clk),
		.coreid             (0),
		.gpr_0              (rf_regs_nxt[0]),
		.gpr_1              (rf_regs_nxt[1]),
		.gpr_2              (rf_regs_nxt[2]),
		.gpr_3              (rf_regs_nxt[3]),
		.gpr_4              (rf_regs_nxt[4]),
		.gpr_5              (rf_regs_nxt[5]),
		.gpr_6              (rf_regs_nxt[6]),
		.gpr_7              (rf_regs_nxt[7]),
		.gpr_8              (rf_regs_nxt[8]),
		.gpr_9              (rf_regs_nxt[9]),
		.gpr_10             (rf_regs_nxt[10]),
		.gpr_11             (rf_regs_nxt[11]),
		.gpr_12             (rf_regs_nxt[12]),
		.gpr_13             (rf_regs_nxt[13]),
		.gpr_14             (rf_regs_nxt[14]),
		.gpr_15             (rf_regs_nxt[15]),
		.gpr_16             (rf_regs_nxt[16]),
		.gpr_17             (rf_regs_nxt[17]),
		.gpr_18             (rf_regs_nxt[18]),
		.gpr_19             (rf_regs_nxt[19]),
		.gpr_20             (rf_regs_nxt[20]),
		.gpr_21             (rf_regs_nxt[21]),
		.gpr_22             (rf_regs_nxt[22]),
		.gpr_23             (rf_regs_nxt[23]),
		.gpr_24             (rf_regs_nxt[24]),
		.gpr_25             (rf_regs_nxt[25]),
		.gpr_26             (rf_regs_nxt[26]),
		.gpr_27             (rf_regs_nxt[27]),
		.gpr_28             (rf_regs_nxt[28]),
		.gpr_29             (rf_regs_nxt[29]),
		.gpr_30             (rf_regs_nxt[30]),
		.gpr_31             (rf_regs_nxt[31])
	);

    DifftestTrapEvent DifftestTrapEvent(
		.clock              (clk),
		.coreid             (0),
		.valid              (wb_trap_valid),
		.code               (wb_trap_code),
		.pc                 (wb_trap_pc),
		.cycleCnt           (trap_cycle_cnt),
		.instrCnt           (trap_instr_cnt)
	);

	DifftestCSRState DifftestCSRState(
		.clock              (clk),
		.coreid             (0),
		.priviledgeMode     (3),
		.mstatus            (0),
		.sstatus            (0 /* mstatus & 64'h800000030001e000 */),
		.mepc               (0),
		.sepc               (0),
		.mtval              (0),
		.stval              (0),
		.mtvec              (0),
		.stvec              (0),
		.mcause             (0),
		.scause             (0),
		.satp               (0),
		.mip                (0),
		.mie                (0),
		.mscratch           (0),
		.sscratch           (0),
		.mideleg            (0),
		.medeleg            (0)
	);
`endif
endmodule
`endif
