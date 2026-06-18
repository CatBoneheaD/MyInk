#!/bin/bash
# ============================================================================
# MyInk: пересборка → стабильная подпись → установка «в один клик».
#
# Почему права macOS больше НЕ слетают:
#   macOS привязывает выданные разрешения (Микрофон / Мониторинг ввода /
#   Универсальный доступ) к паре  bundle id + Designated Requirement (DR).
#   DR у нас фиксирован сертификатом «MyInk Local Signing»:
#     identifier "com.prakashjoshipax.VoiceInk" and certificate leaf = H"dae2ff…"
#   Пока каждая сборка подписывается ЭТИМ сертификатом, DR один и тот же →
#   права, выданные один раз, держатся через все будущие пересборки.
#   Поэтому здесь НЕТ `tccutil reset` — он бы как раз и сбросил права.
#
# Использование:
#   ./rebuild.sh                       # собрать, подписать, поставить в /Applications/MyInk.app
#   ./rebuild.sh "/Applications/MyInk v3.app"   # другой путь (версионная копия)
#   SKIP_BUILD=1 ./rebuild.sh          # без пересборки: только переподписать+поставить то, что в ~/Downloads
# ============================================================================
set -euo pipefail

APP_DEST="${1:-/Applications/MyInk.app}"
SRC_DIR="$HOME/Desktop/VoiceInk"
SIGN_DIR="$HOME/VoiceInk-Dependencies/signing"
KC="$HOME/Library/Keychains/myink-signing.keychain-db"
KCPW="myink"
IDENTITY="MyInk Local Signing"
ENT="$SIGN_DIR/myink-ent.plist"
BUILT="$HOME/Downloads/VoiceInk.app"

# --- 1. Гарантируем наличие подписи (self-heal из pem, если связку удалили) ---
ensure_identity() {
  if security unlock-keychain -p "$KCPW" "$KC" 2>/dev/null \
     && security find-certificate -c "$IDENTITY" "$KC" >/dev/null 2>&1; then
    return 0
  fi
  echo "→ Сертификата нет — пересоздаю связку ключей из pem…"
  security delete-keychain "$KC" 2>/dev/null || true
  security create-keychain -p "$KCPW" "$KC"
  security set-keychain-settings "$KC"            # без авто-лока по таймауту
  security unlock-keychain -p "$KCPW" "$KC"
  local p12=/tmp/myink-rebuild.p12
  openssl pkcs12 -export -out "$p12" \
    -inkey "$SIGN_DIR/myink-key.pem" -in "$SIGN_DIR/myink-cert.pem" \
    -name "$IDENTITY" -passout "pass:$KCPW"
  security import "$p12" -k "$KC" -P "$KCPW" -A -T /usr/bin/codesign
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCPW" "$KC" >/dev/null
  rm -f "$p12"
}

# --- держим связку в search-list, чтобы codesign её видел ---
add_to_search_list() {
  local cur; cur=$(security list-keychains -d user | sed 's/[" ]//g' | tr '\n' ' ')
  case "$cur" in *"$KC"*) ;; *) security list-keychains -d user -s "$KC" $cur ;; esac
}

# --- Обезвредить Sparkle ---
# Иначе при первом запуске автообновление качает «обновление» с официального
# канала VoiceInk (SUFeedURL в Info.plist) и ПОЛНОСТЬЮ заменяет наш LOCAL_BUILD
# на официальный нотаризованный VoiceInk (Team V6J6A3VWY2) — с реальным триалом
# и строкой «Your trial has expired…». Поэтому глушим обновления в собранном .app.
# Вызывается ДО sign_app: правка Info.plist ломает подпись, а sign_app её заново
# запечатывает.
neutralize_sparkle() {
  local plist="$1/Contents/Info.plist"
  plutil -remove  SUFeedURL                       "$plist" 2>/dev/null || true
  plutil -replace SUEnableAutomaticChecks  -bool   false   "$plist" 2>/dev/null || true
  plutil -replace SUAutomaticallyUpdate    -bool   false   "$plist" 2>/dev/null || true
  plutil -replace SUEnableInstallerLauncherService -bool false "$plist" 2>/dev/null || true
  plutil -replace SUScheduledCheckInterval -integer 0       "$plist" 2>/dev/null || true
  echo "✓ Sparkle обезврежен (SUFeedURL удалён, авто-обновления выключены)"
}

sign_app() {
  local app="$1"
  security unlock-keychain -p "$KCPW" "$KC"
  # debug-сборка выносит эти dylib рядом с бинарём — их подписываем ОТДЕЛЬНО
  local d
  for d in "$app/Contents/MacOS/VoiceInk.debug.dylib" "$app/Contents/MacOS/__preview.dylib"; do
    [ -f "$d" ] && codesign --force -s "$IDENTITY" --keychain "$KC" "$d"
  done
  codesign --force --deep -s "$IDENTITY" --keychain "$KC" --entitlements "$ENT" "$app"
  codesign --verify --strict "$app"
  echo -n "✓ подпись: "; codesign -dvv "$app" 2>&1 | grep -i "Authority=" | head -1
}

ensure_identity
add_to_search_list

# --- 2. Сборка (если не SKIP_BUILD) ---
if [ "${SKIP_BUILD:-0}" != "1" ]; then
  ( cd "$SRC_DIR" && make local )
fi
[ -d "$BUILT" ] || { echo "✗ Не нашёл собранный $BUILT (запусти без SKIP_BUILD)"; exit 1; }

# --- 2.5 Обезвредить Sparkle (до подписи — sign_app заново запечатает Info.plist) ---
neutralize_sparkle "$BUILT"

# --- 3. Подпись ---
sign_app "$BUILT"

# --- 4. Установка (БЕЗ tccutil reset — права держатся, DR тот же) ---
osascript -e 'quit app "MyInk"' 2>/dev/null || true
pkill -x VoiceInk 2>/dev/null || true
sleep 1
rm -rf "$APP_DEST"
ditto "$BUILT" "$APP_DEST"
xattr -cr "$APP_DEST"
LSREG="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
"$LSREG" -f "$APP_DEST" 2>/dev/null || true
open "$APP_DEST"
echo ""
echo "✓ Готово: $APP_DEST"
echo "  Права macOS сохранены — переподпись стабильным сертификатом, DR не менялся."
echo "  Если это ПЕРВАЯ установка на машине — права (Микрофон / Мониторинг ввода /"
echo "  Универсальный доступ) надо выдать ОДИН раз; дальше держатся всегда."
