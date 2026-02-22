# FAQ 与故障排查

## 1. `crosvm` 提示权限或内存错误

现象：

- `Out of memory (os error 12)`
- 初始化失败

处理：

1. 确认在 root 下执行。
2. 启动前确保 `ulimit -l unlimited`（`run_vm_safe.sh` 已内置）。
3. 查看 dmesg 是否存在 gunyah parcel 分配失败。

## 2. VM 能启动但无网络

处理顺序：

1. 检查状态文件：

```sh
su -c 'cat /data/local/tmp/pvm-gunyah-lab-state/network.env'
```

2. 检查链命中：

```sh
su -c 'iptables -L PKVM_SAFE_FWD -vn; iptables -t nat -L PKVM_SAFE_NAT -vn'
```

3. 检查 `TO_SUBNET_RULE_PREF` 是否过低。
4. 运行 `test_network_regression.sh` 获取标准日志。

## 3. 自动上游选到了错误接口

处理：

1. 确认接口是否具备 global 地址和 default route。
2. 可手工固定接口测试：

```sh
su -c 'UPSTREAM_IFACE=tun0 ROUTE_TABLE=tun0 sh scripts/run_vm_safe.sh'
```

3. 若固定可用，自动不可用，附日志提 issue。

## 4. 清理后仍有残留

处理：

1. 再执行一次 `safe_remove_all.sh`。
2. 手工查 `ip rule` 与 `iptables -S`。
3. 确认没有同名自定义链被其他项目复用。

## 5. 如何保证持久化 VM 稳定

1. 系统盘镜像固定路径，不要每次临时生成。
2. 所有配置写入 `config/default.env`。
3. 每次升级脚本先跑回归。
4. 改动前必做快照。
