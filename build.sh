#!/bin/zsh
set -e
cd "$(dirname "$0")"

pkill -x Gabiru 2>/dev/null || true

xcodegen generate >/dev/null
if ! xcodebuild -project Gabiru.xcodeproj -scheme Gabiru -configuration Debug -derivedDataPath build -destination 'platform=macOS' build > /tmp/gabiru_xcodebuild.log 2>&1; then
    grep -E "error:" /tmp/gabiru_xcodebuild.log | head -20
    exit 1
fi

APP="build/Build/Products/Debug/Gabiru.app"

# Mantém a assinatura ad-hoc com um requisito designado estável, para o TCC
# (permissões de tela, câmera e microfone) reconhecer o app entre builds.
codesign --force --sign - --requirements '=designated => identifier "com.gustavo.gabiru"' "$APP" >/dev/null

open "$APP"
echo "Gabiru compilado, assinado e aberto."
