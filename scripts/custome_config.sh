#!/bin/bash
#
# FriendlyWrt 25.12 / NanoPi R28S (RK3528)
# Minimal travel-router package set with offline-ready LuCI plugins.
#
# This script is sourced from the repository rootfs build workflow.
#

set -Eeuo pipefail

PROJECT_DIR="$PWD"
FWRT_DIR="$PROJECT_DIR/friendlywrt"
CONFIG="$PROJECT_DIR/configs/rockchip/01-nanopi"
BUILD_SCRIPT="$PROJECT_DIR/scripts/build.sh"
THIRD_PARTY="$PROJECT_DIR/third_party"

echo "=================================================="
echo " FriendlyWrt 25.12 / NanoPi R28S customization"
echo "=================================================="

for required in "$FWRT_DIR/package" "$CONFIG" "$BUILD_SCRIPT"; do
    if [ ! -e "$required" ]; then
        echo "ERROR: Required build path not found: $required"
        exit 1
    fi
done

mkdir -p "$THIRD_PARTY"

# --------------------------------------------------
# Helpers
# --------------------------------------------------

set_config() {
    local symbol="$1"
    local value="$2"

    sed -i \
        -e "/^${symbol}=/d" \
        -e "/^# ${symbol} is not set$/d" \
        "$CONFIG"

    if [ "$value" = "y" ]; then
        printf '%s=y\n' "$symbol" >> "$CONFIG"
    else
        printf '# %s is not set\n' "$symbol" >> "$CONFIG"
    fi
}

clone_pinned() {
    local repository="$1"
    local branch="$2"
    local commit="$3"
    local destination="$4"

    rm -rf "$destination"
    git clone --depth=1 --branch "$branch" \
        "https://github.com/${repository}.git" "$destination"

    local current
    current="$(git -C "$destination" rev-parse HEAD)"

    if [ "$current" != "$commit" ]; then
        echo "Pinning ${repository} to ${commit}"
        git -C "$destination" fetch --depth=1 origin "$commit"
        git -C "$destination" checkout --detach "$commit"
    fi

    current="$(git -C "$destination" rev-parse HEAD)"
    if [ "$current" != "$commit" ]; then
        echo "ERROR: Failed to pin ${repository} to expected commit."
        exit 1
    fi
}

# --------------------------------------------------
# 1. Remove unnecessary preselected applications
#    UPnP, watchcat, wireless, USB and kernel drivers
#    are intentionally retained.
# --------------------------------------------------

REMOVE_PACKAGES=(
    aria2
    aria2-openssl
    luci-app-aria2

    adblock
    luci-app-adblock
    smartdns
    luci-app-smartdns

    collectd
    collectd-mod-cpu
    collectd-mod-cpufreq
    collectd-mod-df
    collectd-mod-interface
    collectd-mod-iwinfo
    collectd-mod-load
    collectd-mod-memory
    collectd-mod-network
    collectd-mod-rrdtool
    collectd-mod-thermal
    collectd-mod-uptime
    collectd-mod-wireless
    luci-app-statistics
    rrdtool1
    librrd1

    minidlna
    luci-app-minidlna

    samba4-server
    samba4-libs
    luci-app-samba4
    wsdd2
    vsftpd

    nlbwmon
    luci-app-nlbwmon

    sqm-scripts
    luci-app-sqm

    ddns-scripts
    ddns-scripts-services
    luci-app-ddns

    hd-idle
    luci-app-hd-idle

    ttyd
    luci-app-ttyd

    coremark
    iperf
    iperf3

    luci-theme-material
    luci-theme-openwrt-2020
)

for pkg in "${REMOVE_PACKAGES[@]}"; do
    set_config "CONFIG_PACKAGE_${pkg}" "n"
done

# Disable broad build selections. Explicit hardware and network
# driver selections in the upstream config are left untouched.
for option in \
    CONFIG_ALL_KMODS \
    CONFIG_ALL_NONSHARED \
    CONFIG_MAKE_TOOLCHAIN \
    CONFIG_SDK \
    CONFIG_IB
do
    set_config "$option" "n"
done

# --------------------------------------------------
# 2. Fetch pinned plugin sources
# --------------------------------------------------

echo "Fetching MosDNS v5..."
clone_pinned \
    "sbwml/luci-app-mosdns" \
    "v5" \
    "a8a6caffe04167dbb17407a63463eb4ce7243873" \
    "$FWRT_DIR/package/mosdns"

echo "Fetching V2Ray GeoData..."
clone_pinned \
    "sbwml/v2ray-geodata" \
    "master" \
    "2e3845caae172326f02b3406048c7a3613f3dee5" \
    "$FWRT_DIR/package/v2ray-geodata"

echo "Fetching OpenClash..."
OPENCLASH_SRC="$THIRD_PARTY/OpenClash"
clone_pinned \
    "vernesong/OpenClash" \
    "master" \
    "e553e82e01c697aefbe1555261a503f425e00ccd" \
    "$OPENCLASH_SRC"

rm -rf "$FWRT_DIR/package/luci-app-openclash"
cp -a "$OPENCLASH_SRC/luci-app-openclash" \
    "$FWRT_DIR/package/luci-app-openclash"

echo "Fetching AdGuardHome core and LuCI app..."
AGH_SRC="$THIRD_PARTY/luci-app-adguardhome"
clone_pinned \
    "zouchanggan/luci-app-adguardhome" \
    "main" \
    "3d69382d2bd78e32855b696c7f007fc12386872d" \
    "$AGH_SRC"

rm -rf "$FWRT_DIR/package/adguardhome"
rm -rf "$FWRT_DIR/package/luci-app-adguardhome"
cp -a "$AGH_SRC/adguardhome" "$FWRT_DIR/package/adguardhome"
cp -a "$AGH_SRC/luci-app-adguardhome" \
    "$FWRT_DIR/package/luci-app-adguardhome"

echo "Fetching vlmcsd..."
clone_pinned \
    "dwfreed/openwrt-vlmcsd" \
    "main" \
    "525f5b78e6d3470e91cfad73a3a329960f33b678" \
    "$FWRT_DIR/package/vlmcsd"

echo "Fetching vlmcsd LuCI app..."
clone_pinned \
    "openwrt-develop/luci-app-vlmcsd" \
    "master" \
    "a20e7bd105cec877e3d2f2eed1f6c2326ac4034d" \
    "$FWRT_DIR/package/luci-app-vlmcsd"

echo "Fetching ZeroTier LuCI app..."
clone_pinned \
    "Ser9ei/luci-app-zerotier" \
    "master" \
    "1e8ef5fe225c1bce32691e2f69543d6fb94dcabb" \
    "$FWRT_DIR/package/luci-app-zerotier"

echo "Fetching Mihomo source..."
clone_pinned \
    "MetaCubeX/mihomo" \
    "Meta" \
    "af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0" \
    "$THIRD_PARTY/mihomo"

# --------------------------------------------------
# 3. Set DNS defaults to match the agreed architecture
# --------------------------------------------------

MOSDNS_UCI="$FWRT_DIR/package/mosdns/luci-app-mosdns/root/etc/config/mosdns"
OPENCLASH_UCI="$FWRT_DIR/package/luci-app-openclash/root/etc/config/openclash"
AGH_UCI="$FWRT_DIR/package/luci-app-adguardhome/root/etc/config/AdGuardHome"

for file in "$MOSDNS_UCI" "$OPENCLASH_UCI" "$AGH_UCI"; do
    if [ ! -f "$file" ]; then
        echo "ERROR: Expected plugin default config not found: $file"
        exit 1
    fi
done

# MosDNS is installed but not started; when enabled, its redirect
# remains available. Its DNS cache is disabled by default.
sed -i "s/option cache '1'/option cache '0'/" "$MOSDNS_UCI"

# OpenClash is installed but not started. MosDNS is the only DNS
# interception entry point, so OpenClash DNS redirection is off.
sed -i "s/option enable_redirect_dns '1'/option enable_redirect_dns '0'/" \
    "$OPENCLASH_UCI"

# AGH's upstream package default is enabled='0'; keep it disabled.
grep -q "option enabled '0'" "$AGH_UCI"

grep -q "option cache '0'" "$MOSDNS_UCI"
grep -q "option enable_redirect_dns '0'" "$OPENCLASH_UCI"

# --------------------------------------------------
# 4. Resolve duplicate packages after feeds are installed
#
# FriendlyWrt runs feeds update/install inside scripts/build.sh.
# Patch that point so the upstream MosDNS / GeoData feed links
# cannot conflict with the pinned sbwml source tree above.
# --------------------------------------------------

python3 - "$BUILD_SCRIPT" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text()

needle = "./scripts/feeds update -a && ./scripts/feeds install -a"
marker = "# CUSTOM_MOSDNS_PACKAGE_OVERRIDE"

if marker not in source:
    if source.count(needle) != 1:
        raise SystemExit(
            "ERROR: FriendlyWrt build.sh feed-install hook changed; "
            "cannot safely apply MosDNS package override."
        )

    replacement = (
        needle
        + "\n\t\t"
        + marker
        + "\n\t\trm -f package/feeds/packages/mosdns "
          "package/feeds/packages/v2ray-geodata "
          "package/feeds/packages/geo2txt "
          "package/feeds/luci/luci-app-mosdns"
    )
    source = source.replace(needle, replacement, 1)
    path.write_text(source)
PY

# --------------------------------------------------
# 5. Enable required packages
# --------------------------------------------------

ENABLE_PACKAGES=(
    # OpenClash dependencies
    dnsmasq-full
    bash
    curl
    ca-bundle
    ip-full
    ruby
    ruby-yaml
    unzip
    luci-compat
    kmod-tun
    kmod-nft-tproxy

    # MosDNS v5 and GeoData
    mosdns
    luci-app-mosdns
    geo2txt
    v2ray-geoip
    v2ray-geosite

    # OpenClash LuCI
    luci-app-openclash

    # AdGuardHome: include the actual core for offline use
    adguardhome
    luci-app-adguardhome

    # UPnP
    miniupnpd
    miniupnpd-nftables
    luci-app-upnp

    # KMS
    vlmcsd
    luci-app-vlmcsd

    # ZeroTier
    zerotier
    luci-app-zerotier
)

for pkg in "${ENABLE_PACKAGES[@]}"; do
    set_config "CONFIG_PACKAGE_${pkg}" "y"
done

# The AGH LuCI package has an optional binary switch. Enable it
# explicitly so the AGH core is part of the firmware as well.
set_config "CONFIG_PACKAGE_luci-app-adguardhome_INCLUDE_binary" "y"

# --------------------------------------------------
# 6. Summary / sanity checks
# --------------------------------------------------

echo
echo "=================================================="
echo " Custom configuration completed"
echo " Target: FriendlyWrt 25.12 / RK3528 / R28S"
echo "=================================================="

echo "Preinstalled:"
printf '  - %s\n' "${ENABLE_PACKAGES[@]}"

echo
echo "Removed optional packages:"
printf '  - %s\n' "${REMOVE_PACKAGES[@]}"

echo
echo "Runtime defaults:"
echo "  - MosDNS: installed, disabled until configured; cache=0"
echo "  - OpenClash: installed, disabled; DNS redirect=0"
echo "  - Mihomo: source pinned; compiled by the Actions workflow"
echo "  - AdGuardHome: core + LuCI installed; enabled=0"
echo "  - UPnP: retained"
echo "  - vlmcsd: installed"
echo "  - ZeroTier: installed"

echo
echo "The upstream R28S device image is selected separately by"
echo "the rk3528 manifest and device/friendlyelec/rk3528/base.mk."
echo "Hardware and kernel driver selections have not been stripped."
echo "=================================================="
