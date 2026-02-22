# pkvm 与 pkvmfw 区别说明

## 1. 概念

1. pKVM
   - Android 受保护虚拟化整体能力。
   - 由内核、hypervisor、用户态组件共同构成。

2. pvmfw
   - protected VM firmware。
   - 在 protected 启动链中优先执行，负责校验和引导。

## 2. 常见误区

1. 误区：`pvmfw` 就是虚拟机。
   - 纠正：`pvmfw` 不是完整 VM，它是固件阶段。

2. 误区：有 pvmfw 分区就一定能跑任何镜像。
   - 纠正：还需要满足签名、overlay、instance 盘等校验条件。

3. 误区：root 可以绕过所有限制。
   - 纠正：root 可能绕过部分链路，但不等于绕过所有策略与服务约束。

## 3. 实战建议

1. 第一阶段
   - 用 `--protected-vm-without-firmware` 做最小能力验证。

2. 第二阶段
   - 在保证可回滚前提下评估 `--protected-vm` 路线。

3. 第三阶段
   - 若要进入 pvmfw 深水区，必须补齐风险控制与恢复方案。
