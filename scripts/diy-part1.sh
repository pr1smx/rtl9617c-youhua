#!/bin/bash
# Pull optional LuCI plugins (luci-app-openclash + pr1smx/luci-app-atv-mdns-relay)
# and apply Rust build fixes for rustdesk-server.
set -u

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

PLUGINS="
luci-app-openclash|https://github.com/vernesong/OpenClash|master|luci-app-openclash
"

clone() {
  local url="$1" dir="$2" br="$3"
  if [ -n "$br" ]; then
    git clone --depth 1 -b "$br" "$url" "$dir" >/dev/null 2>&1
  else
    git clone --depth 1 "$url" "$dir" >/dev/null 2>&1
  fi
}

add_plugin() {
  local name="$1" url="$2" br="$3" sub="$4"
  if find package -maxdepth 5 -type d -name "$name" 2>/dev/null | grep -q .; then
    echo "跳过 $name：源码树已存在同名包"
    return 0
  fi
  local tmp src=""
  tmp="$(mktemp -d)/src"
  if ! clone "$url" "$tmp" "$br"; then
    echo "::warning::$name 拉取失败，跳过"
    return 0
  fi
  if [ -n "$sub" ] && [ -f "$tmp/$sub/Makefile" ]; then
    src="$tmp/$sub"
  elif [ -f "$tmp/$name/Makefile" ]; then
    src="$tmp/$name"
  elif [ -f "$tmp/Makefile" ]; then
    src="$tmp"
  fi
  if [ -z "$src" ]; then
    echo "::warning::$name 未找到 Makefile，跳过"
    return 0
  fi
  rm -rf "$PKG_DIR/$name"
  cp -r "$src" "$PKG_DIR/$name"
  echo "✅ $name -> $PKG_DIR/$name"
}

while IFS='|' read -r name url br sub; do
  [ -z "$name" ] && continue
  add_plugin "$name" "$url" "$br" "$sub"
done <<EOF
$PLUGINS
EOF

# ---- pr1smx/luci-app-atv-mdns-relay (Go arm64 + LuCI) ----
ATV_TMP="$(mktemp -d)/src"
if git clone --depth 1 -b main https://github.com/pr1smx/luci-app-atv-mdns-relay.git "$ATV_TMP" >/dev/null 2>&1; then
  rm -rf "$PKG_DIR/luci-app-atv-mdns-relay"
  mkdir -p "$PKG_DIR/luci-app-atv-mdns-relay/files"
  if command -v go >/dev/null 2>&1; then
    (cd "$ATV_TMP" && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags="-s -w" -o "$PWD/atv-mdns-relay" ./cmd/atv-mdns-relay)
    cp "$ATV_TMP/atv-mdns-relay" "$PKG_DIR/luci-app-atv-mdns-relay/files/atv-mdns-relay"
  else
    curl -fsSL "https://github.com/pr1smx/luci-app-atv-mdns-relay/releases/latest/download/atv-mdns-relay-linux-arm64" -o "$PKG_DIR/luci-app-atv-mdns-relay/files/atv-mdns-relay"
  fi
  chmod 755 "$PKG_DIR/luci-app-atv-mdns-relay/files/atv-mdns-relay"
  cp -r "$ATV_TMP/root" "$PKG_DIR/luci-app-atv-mdns-relay/files/root"
  cp -r "$ATV_TMP/htdocs" "$PKG_DIR/luci-app-atv-mdns-relay/files/htdocs"
  sed 's/^    /\t/' > "$PKG_DIR/luci-app-atv-mdns-relay/Makefile" <<'ATVMK'
include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-atv-mdns-relay
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

STRIP:=:
RSTRIP:=:

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-atv-mdns-relay
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Apple TV mDNS Relay over WireGuard
  DEPENDS:=+luci-base
endef

define Package/luci-app-atv-mdns-relay/conffiles
/etc/config/atv-mdns-relay
endef

define Build/Compile
    true
endef

define Package/luci-app-atv-mdns-relay/install
    $(INSTALL_DIR) $(1)/usr/bin
    $(INSTALL_BIN) ./files/atv-mdns-relay $(1)/usr/bin/atv-mdns-relay
    $(INSTALL_DIR) $(1)/etc/config
    $(INSTALL_CONF) ./files/root/etc/config/atv-mdns-relay $(1)/etc/config/atv-mdns-relay
    $(INSTALL_DIR) $(1)/etc/init.d
    $(INSTALL_BIN) ./files/root/etc/init.d/atv-mdns-relay $(1)/etc/init.d/atv-mdns-relay
    $(INSTALL_DIR) $(1)/usr/share/luci/menu.d
    $(INSTALL_DATA) ./files/root/usr/share/luci/menu.d/luci-app-atv-mdns-relay.json $(1)/usr/share/luci/menu.d/luci-app-atv-mdns-relay.json
    $(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
    $(INSTALL_DATA) ./files/root/usr/share/rpcd/acl.d/luci-app-atv-mdns-relay.json $(1)/usr/share/rpcd/acl.d/luci-app-atv-mdns-relay.json
    $(INSTALL_DIR) $(1)/www/luci-static/resources/view
    $(INSTALL_DATA) ./files/htdocs/luci-static/resources/view/atv-mdns-relay.js $(1)/www/luci-static/resources/view/atv-mdns-relay.js
endef

$(eval $(call BuildPackage,luci-app-atv-mdns-relay))
ATVMK
  rm -rf "$ATV_TMP"
  echo "✅ luci-app-atv-mdns-relay -> $PKG_DIR/luci-app-atv-mdns-relay"
else
  echo "::warning::luci-app-atv-mdns-relay 拉取失败"
fi

# ---- rust host 构建修复（避免 ci-llvm 404）----
RUST_MK="feeds/packages/lang/rust/Makefile"
if [ -f "$RUST_MK" ] && grep -q 'llvm.download-ci-llvm=true' "$RUST_MK"; then
  sed -i 's/llvm\.download-ci-llvm=true/llvm.download-ci-llvm=false/' "$RUST_MK"
  echo "✅ rust Makefile: download-ci-llvm=true -> false"
fi

# ---- Rust 离线 crates 修复（允许 cargo 在线拉取 Cargo.lock 依赖）----
RUST_PKG_MK="include/rust-package.mk"
if [ -f "$RUST_PKG_MK" ] && grep -q 'CARGO_PKG_ARGS = $(if $(PKG_SKIP_DOWNLOAD),,--offline)' "$RUST_PKG_MK"; then
  sed -i 's|CARGO_PKG_ARGS = $(if $(PKG_SKIP_DOWNLOAD),,--offline)|CARGO_PKG_ARGS =|' "$RUST_PKG_MK"
  echo "✅ rust-package.mk: 已去掉全局 --offline"
fi

echo "diy-part1.sh 完成（openclash + luci-app-atv-mdns-relay + rust 修复）"
