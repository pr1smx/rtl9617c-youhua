#!/usr/bin/env bash
# Run make defconfig once, then verify target/subtarget/profile selection
# and that proxy plugin cores are NOT selected (user downloads them himself).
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

# ---- 代理核心检查：这些不该被编进固件，体积大头 ----
# luci-app-openclash 只装界面，clash 核心本来就不在固件里
# passwall 的 INCLUDE_* 若被打开会带入 xray/sing-box 等核心，这里强制校验
CORE_SYMS=(
  "PACKAGE_luci-app-passwall_INCLUDE_Xray"
  "PACKAGE_luci-app-passwall_INCLUDE_SingBox"
  "PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Client"
  "PACKAGE_luci-app-passwall_INCLUDE_ShadowsocksR_Libev_Client"
  "PACKAGE_luci-app-passwall_INCLUDE_V2ray_Plugin"
  "PACKAGE_luci-app-passwall_INCLUDE_Simple_Obfs"
  "PACKAGE_luci-app-passwall_INCLUDE_Geoview"
  "PACKAGE_luci-app-passwall_INCLUDE_SmartDNS"
  "PACKAGE_luci-app-passwall_INCLUDE_Haproxy"
)
BAD=""
for s in "${CORE_SYMS[@]}"; do
  if grep -q "^CONFIG_${s}=y" .config; then
    BAD="${BAD} ${s}"
  fi
done
if [ -n "$BAD" ]; then
  echo "::warning::以下 PassWall 核心被意外选中（会增大固件）:${BAD}"
  echo "::warning::如需精简，请确认 configs/common.config 中对应 INCLUDE_*=n"
else
  echo "代理核心校验通过：passwall/openclash 均未编译核心（用户自行下载）"
fi

# 确认两个界面包本身已启用
grep -q '^CONFIG_PACKAGE_luci-app-passwall=y' .config || \
  echo "::warning::luci-app-passwall 界面未启用"
grep -q '^CONFIG_PACKAGE_luci-app-openclash=y' .config || \
  echo "::warning::luci-app-openclash 界面未启用"

# ---- eBPF / BTF / daed 校验 ----
for sym in \
  CONFIG_USE_LLVM_HOST=y \
  CONFIG_KERNEL_DEBUG_INFO_BTF=y \
  CONFIG_KERNEL_KPROBES=y \
  CONFIG_PACKAGE_daed=y \
  CONFIG_PACKAGE_luci-app-daed=y; do
  grep -q "^${sym}$" .config || {
    echo "::error::defconfig 校验失败，缺少 ${sym}"
    grep -E 'USE_LLVM|BPF_TOOLCHAIN|DEBUG_INFO_BTF|KPROBES|PACKAGE_daed' .config | head -n 40 || true
    exit 1
  }
done
echo "eBPF / BTF / daed 校验通过"
