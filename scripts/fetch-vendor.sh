#!/usr/bin/env bash
# 拉取 iOS 用的 CPython 运行时 + 网关源码到 Vendor/
# 用法：./scripts/fetch-vendor.sh
set -euo pipefail

cd "$(dirname "$0")/.."

PY_TAG="${PY_TAG:-3.13-b19}"
PY_VERSION="${PY_TAG%%-*}"
PY_BUILD="${PY_TAG##*-}"
ARCHIVE="Python-${PY_VERSION}-iOS-support.${PY_BUILD}.tar.gz"
URL="https://github.com/beeware/Python-Apple-support/releases/download/${PY_TAG}/${ARCHIVE}"

mkdir -p Vendor

if [ -d Vendor/Python.xcframework ]; then
  echo "Python.xcframework 已存在，跳过下载"
else
  echo "下载 $URL"
  curl -L --fail --retry 3 --retry-delay 2 -o /tmp/pyios-support.tar.gz "$URL"
  tar xzf /tmp/pyios-support.tar.gz -C Vendor
  rm -f /tmp/pyios-support.tar.gz
fi

if [ -d Vendor/gateway ]; then
  echo "gateway 已存在，跳过克隆"
else
  echo "克隆 workbuddy2api-hub"
  git clone --depth 1 https://github.com/niyouqianma/workbuddy2api-hub Vendor/gateway
  rm -rf Vendor/gateway/.git
fi

echo "Vendor 体积：$(du -sh Vendor | cut -f1)"
