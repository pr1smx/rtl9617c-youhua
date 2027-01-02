#!/usr/bin/env bash
# Run make defconfig once, then verify target/subtarget/profile selection,
# removed packages stay excluded, and required services/eBPF options are enabled.
set -euo pipefail

SRC="${1:-$(pwd)}"
cd "$SRC"

make defconfig

grep -q '^CONFIG_TARGET_taurus=y' .config || {
  echo "::error::目标平台未选中 CONFIG_TARGET_taurus"; exit 1; }
grep -q '^CONFIG_TARGET_taurus_generic=y' .config || {
  echo "::error::Subtarget 未选中 CONFIG_TARGET_taurus_generic"; exit 1; }

N=$(grep -c '^CONFIG_TARGET_taurus_generic_DEVICE_.*=y' .config || true)
if [ "$N" -ne 1 ]; then
  echo "::error::应只选中 1 个机型，实际 $N 个"
  grep '^CONFIG_TARGET_taurus_generic_DEVICE_' .config || true
  exit 1
fi

echo "配置校验通过: $(grep '^CONFIG_TARGET_taurus_generic_DEVICE_.*=y' .config)"

# ---- 已移除包校验：确保不会被意外重新选中 ----
for sym in \
  CONFIG_PACKAGE_luci-app-openclash=y \
  CONFIG_PACKAGE_udp2raw=y \
  CONFIG_PACKAGE_udpspeeder=y; do
  if grep -q "^${sym}$" .config; then
    echo "::error::defconfig 校验失败，已移除的包仍被选中：${sym}"
    exit 1
  fi
done
echo "已移除包校验通过：openclash / udp2raw / udpspeeder 均未启用"

# ---- eBPF / BTF / 保留服务校验 ----
for sym in \
  CONFIG_USE_LLVM_HOST=y \
  CONFIG_KERNEL_DEBUG_INFO_BTF=y \
  CONFIG_KERNEL_KPROBES=y \
  CONFIG_PACKAGE_daed=y \
  CONFIG_PACKAGE_luci-app-daed=y \
  CONFIG_PACKAGE_luci-app-atv-mdns-relay=y \
  CONFIG_PACKAGE_banip=y \
  CONFIG_PACKAGE_luci-app-banip=y \
  CONFIG_PACKAGE_ddns-go=y \
  CONFIG_PACKAGE_luci-app-ddns-go=y \
  CONFIG_PACKAGE_rustdesk-server=y \
  CONFIG_PACKAGE_luci-app-rustdesk-server=y; do
  grep -q "^${sym}$" .config || {
    echo "::error::defconfig 校验失败，缺少 ${sym}"
    grep -E 'USE_LLVM|BPF_TOOLCHAIN|DEBUG_INFO_BTF|KPROBES|PACKAGE_daed|atv-mdns-relay|banip|ddns-go|rustdesk-server' .config | head -n 40 || true
    exit 1
  }
done
echo "eBPF / BTF / daed / atv-mdns-relay / banip / ddns-go / rustdesk-server 校验通过"
