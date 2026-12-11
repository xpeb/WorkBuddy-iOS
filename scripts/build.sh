#!/bin/bash
# 在 Mac 上构建 WorkBuddy.app（iPhone 真机 / 模拟器）
# 用法：./scripts/build.sh [设备名称|simulator]
set -euo pipefail

cd "$(dirname "$0")/.."

TARGET="${1:-simulator}"

if [ "$TARGET" = "simulator" ]; then
  xcodebuild \
    -project WorkBuddy.xcodeproj \
    -scheme WorkBuddy \
    -configuration Debug \
    -sdk iphonesimulator \
    -derivedDataPath build \
    build | tail -30
  echo "构建产物：build/Build/Products/Debug-iphonesimulator/WorkBuddy.app"
else
  # 真机需要先设置开发团队：
  #   xcodebuild -showBuildSettings 或用 -DEVELOPMENT_TEAM=你的TeamID
  TEAM="${DEVELOPMENT_TEAM:-}"
  ARGS=(
    -project WorkBuddy.xcodeproj
    -scheme WorkBuddy
    -configuration Release
    -destination "platform=iOS,name=${TARGET}"
    -derivedDataPath build
  )
  if [ -n "$TEAM" ]; then
    ARGS+=("DEVELOPMENT_TEAM=${TEAM}" CODE_SIGN_STYLE=Automatic)
  fi
  xcodebuild "${ARGS[@]}" build | tail -30
  echo "构建产物：build/Build/Products/Release-iphoneos/WorkBuddy.app"
fi
