#!/usr/bin/env bash
# 把 CPython 运行时、标准库、网关源码塞进构建出来的 .app
# 用法：./scripts/prepare-app.sh <App.app> [device|simulator] [arm64|x86_64]
set -euo pipefail

cd "$(dirname "$0")/.."

APP="${1:?usage: prepare-app.sh <App.app> [device|simulator] [arm64|x86_64]}"
PLATFORM="${2:-device}"
HOST_ARCH="${3:-arm64}"

XCF="Vendor/Python.xcframework"
GATEWAY_SRC="Vendor/gateway"

if [ ! -d "$XCF" ] || [ ! -d "$GATEWAY_SRC" ]; then
  echo "缺少 Vendor/，先跑 ./scripts/fetch-vendor.sh" >&2
  exit 1
fi

if [ "$PLATFORM" = "simulator" ]; then
  SLICE="ios-arm64_x86_64-simulator"
else
  SLICE="ios-arm64"
fi

if [ "$HOST_ARCH" = "x86_64" ]; then
  ARCH_DIR="lib-x86_64"
else
  ARCH_DIR="lib-arm64"
fi

PYLIB=$(ls "$XCF/lib" | grep '^python3' | head -1)
if [ -z "$PYLIB" ]; then
  echo "找不到标准库目录（Vendor/Python.xcframework/lib/python3.x）" >&2
  exit 1
fi

echo "→ Frameworks/Python.framework ($SLICE)"
rm -rf "$APP/Frameworks/Python.framework"
mkdir -p "$APP/Frameworks"
cp -R "$XCF/$SLICE/Python.framework" "$APP/Frameworks/"

echo "→ python/lib/${PYLIB}（标准库 + ${ARCH_DIR} 的 lib-dynload）"
rm -rf "$APP/python"
mkdir -p "$APP/python/lib"
cp -R "$XCF/lib/$PYLIB" "$APP/python/lib/"
mkdir -p "$APP/python/lib/$PYLIB/lib-dynload"
cp -R "$XCF/$SLICE/$ARCH_DIR/$PYLIB/lib-dynload/." "$APP/python/lib/$PYLIB/lib-dynload/"

echo "→ gateway/（网关源码与看板）"
rm -rf "$APP/gateway"
mkdir -p "$APP/gateway"
cp -R "$GATEWAY_SRC/." "$APP/gateway/"
rm -rf "$APP/gateway/tests" "$APP/gateway/docs" "$APP/gateway/tailwind" "$APP/gateway/.github"
find "$APP/gateway" -name '__pycache__' -type d -prune -exec rm -rf {} +

echo "→ 体积：$(du -sh "$APP" | cut -f1)"
