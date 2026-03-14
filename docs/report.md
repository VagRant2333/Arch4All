# RV64 五级流水线 CPU 实现报告

## 1. 架构概述（五级流水线 + 握手机制 + step）

实现采用五级流水：

1. Fetch
2. Decode
3. Execute
4. Memory
5. Writeback

流水段寄存器在 `vsrc/src/core.sv` 中用 `typedef struct packed` 定义：

- `reg_if_id_t`
- `reg_id_ex_t`
- `reg_ex_mem_t`
- `reg_mem_wb_t`

全局推进条件：

```sv
step = fetch_ok & decode_ok & execute_ok & mem_ok & writeback_ok
```

只有 `step == 1` 时流水段寄存器更新。任一级不 ready（如 Fetch 等 ibus、Execute 等 mul/div）时，全流水停顿。

## 2. 模块划分

实现文件（均在 `vsrc/src/`）：

- `core.sv`：顶层、流水寄存器、forwarding、difftest 接线
- `fetch.sv`：PC、取指请求保持、响应缓冲
- `decode.sv`：译码与控制信号生成
- `execute.sv`：ALU + 多周期 mul/div FSM
- `mem.sv`：bypass stage（为后续 load/store 扩展预留）
- `writeback.sv`：写回、提交、trap 事件
- `regfile.sv`：32x64 GPR（x0 固定为 0），导出 `regs_nxt`

## 3. 译码与控制信号设计

已支持指令：

- 基础：`addi/xori/ori/andi`
- 基础：`add/sub/and/or/xor`
- RV64W：`addiw/addw/subw`
- 选做 M：`mul/div/divu/rem/remu/mulw/divw/divuw/remw/remuw`

译码关键输出：

- `rs1/rs2/rd`
- `imm`（I-type 12bit 符号扩展）
- `alu_op`
- `op2_is_imm`
- `is_word`
- `is_muldiv`
- `muldiv_op`
- `regwrite`
- `is_trap`（识别 `32'h0005_006b`）

W 类语义在 Execute 统一处理：低 32 位运算后符号扩展回 64 位。

## 4. forwarding 设计（优先级与覆盖）

在 EX 级做 forwarding，覆盖 `rs1/rs2` 两路：

1. 优先 `EX/MEM`（i-1）
2. 次选 `MEM/WB`（i-2）
3. 否则使用 regfile

并处理 x0：

- `rd == 0` 不参与 forwarding
- regfile 写 x0 被忽略

该方案覆盖相邻 RAW 冒险，兼容立即数类（只需 `rs1`）和双源类指令。

## 5. ibus 取指握手（请求稳定）

`fetch.sv` 实现请求保持状态机：

- `req_pending` + `req_addr_r` 记录当前未完成请求
- 在 `iresp.data_ok` 前，`ireq.valid` 和 `ireq.addr` 保持不变
- `data_ok` 到达后缓存到 `resp_valid_r/resp_pc_r/resp_instr_r`
- 由流水在 `step` 周期消费响应并更新 `next_pc_r`

`reset` 下强制 `ireq.valid=0`，避免复位期无效请求扰动总线检查。

## 6. mul/div 多周期 FSM 与 stall 策略

`execute.sv` 中 M 扩展采用可综合迭代算法，无 `*`/`/` 运算符：

- 乘法：移位加法（64 次迭代）
- 除法：恢复除法（64 次迭代）

控制方式：

- `busy/mul_busy/div_busy` 指示执行单元占用状态
- 启动 mul/div 后 `execute_ok=0`，全流水停顿
- 迭代结束当拍 `m_done=1`，`execute_ok=1`，同时输出 `ex_valid/ex_wb_data`
- 下一拍清 busy，流水继续推进

边界语义实现：

- 除 0：`div/divu/divw/divuw` 结果为全 1；`rem/remu/remw/remuw` 结果为被除数
- 溢出：`INT_MIN / -1`（含 W 变体）按 RISC-V 语义返回商为 `INT_MIN`、余数为 0
- W 类 mul/div/rem 结果最终都符号扩展为 64 位

## 7. Difftest 接线

在 `core.sv` 完成：

- `DifftestInstrCommit`
  - `valid` 对齐 WB 提交
  - `pc/instr/wen/wdest/wdata` 由 writeback 输出
  - `wdest` 使用 `{3'b0, rd}`
- `DifftestArchIntRegState`
  - `gpr_0..gpr_31` 全连接 `regfile.regs_nxt[]`
- `DifftestTrapEvent`
  - trap 在 WB 提交时上报
  - `code/pc/cycleCnt/instrCnt` 全连接
- `DifftestCSRState`
  - 例化保留，当前字段置 0

## 8. 典型报错与修复

### 8.1 `Unexpected CBus request modification`

原因：取指请求在 `data_ok` 前没有稳定保持。  
修复：Fetch 增加 `req_pending/req_addr_r`，直到 `data_ok` 才允许结束请求。

### 8.2 `%Warning-LATCH`（execute 临时组合变量）

原因：多周期组合逻辑默认赋值不完整。  
修复：统一在 `always_comb` 顶部给默认值，且将临时量改为模块级信号。

### 8.3 仿真环境 `ccache` 权限问题

现象：`/run/user/0/... Permission denied`。  
修复：使用：

```bash
CCACHE_DIR=/tmp/ccache CCACHE_TEMPDIR=/tmp/ccache-tmp
```

### 8.4 仿真环境 JTAG remote_bitbang 异常 abort

该问题来自 difftest 仿真环境（非 RTL 逻辑），在当前沙箱中通过 `LD_PRELOAD=/tmp/rbb_net_stub.so` 规避 socket 异常后可正常跑通测试。

## 9. 测试结果

在当前实现上：

- `make test-lab1`：`HIT GOOD TRAP`
- `make test-lab1-extra`：`HIT GOOD TRAP`
