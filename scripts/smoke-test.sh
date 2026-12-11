#!/usr/bin/env bash
# 在 iOS 模拟器里跑起来，验证内嵌网关能在 127.0.0.1:8788 提供服务
set -euo pipefail

cd "$(dirname "$0")/.."

BUNDLE_ID="com.minis.workbuddy.webview"
ARCH="$(uname -m)"

DEVICE="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
data = json.load(sys.stdin)["devices"]
best = None
for runtime, devices in data.items():
    if "iOS" not in runtime:
        continue
    for device in devices:
        name = device.get("name", "")
        if name.startswith("iPhone"):
            best = name
            break
    if best:
        break
print(best or "")
')"

if [ -z "$DEVICE" ]; then
  echo "找不到可用的 iPhone 模拟器" >&2
  exit 1
fi
echo "模拟器：${DEVICE}（宿主架构 ${ARCH}）"

echo "== 构建 Debug =="
xcodebuild -project WorkBuddy.xcodeproj -scheme WorkBuddy -configuration Debug \
  -sdk iphonesimulator -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath build build | tail -8

APP="build/Build/Products/Debug-iphonesimulator/WorkBuddy.app"
./scripts/prepare-app.sh "$APP" simulator "$ARCH"

echo "== 启动模拟器 =="
xcrun simctl boot "$DEVICE" 2>/dev/null || true
xcrun simctl bootstatus "$DEVICE" -b >/dev/null 2>&1 || true
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl launch "$DEVICE" "$BUNDLE_ID"
echo "已启动，等待网关端口就绪…"

READY=0
for i in $(seq 1 120); do
  if curl -sf -m 2 http://127.0.0.1:8788/ -o /tmp/dash.html; then
    echo "网关在第 ${i} 次探测（约 $((i * 2)) 秒）后就绪"
    READY=1
    break
  fi
  sleep 2
done

if [ "$READY" != "1" ]; then
  echo "== 网关没起来，抓 App 日志 ==" >&2
  xcrun simctl spawn "$DEVICE" log show --last 4m --style compact \
    --predicate 'process == "WorkBuddy"' 2>/dev/null | tail -80 || true
  exit 1
fi

echo "== 看板响应 =="
wc -c /tmp/dash.html
head -c 160 /tmp/dash.html; echo
