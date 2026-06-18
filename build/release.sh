#!/bin/bash
# ============================================================================
# MyInk: выпуск новой версии с авто-апдейтом (Sparkle).
#
# Делает локальную часть релиза:
#   1. поднимает версию в project.pbxproj,
#   2. собирает (make local) и переподписывает codesign-сертификатом,
#   3. пакует MyInk.app.zip,
#   4. подписывает zip Sparkle-ключом и обновляет appcast.xml.
#
# Выкладку в GitHub (Release + Pages) делаешь руками (или через `gh`) —
# см. шаги в конце вывода и в NOTES.md.
#
# Использование:
#   ./release.sh 2.2 212      # MARKETING_VERSION=2.2, CURRENT_PROJECT_VERSION=212
#
# Переменные окружения (поправь под свою машину):
#   SRC_DIR        — исходники VoiceInk с применённым changes.patch
#   SPARKLE_BIN    — папка с generate_appcast/generate_keys/sign_update
#   APPCAST_DIR    — папка, куда кладётся appcast.xml + .zip (потом в Pages/Release)
# ============================================================================
set -euo pipefail

VERSION="${1:?Укажи версию, напр.: ./release.sh 2.2 212}"
BUILD="${2:?Укажи build-номер (растущее число), напр.: ./release.sh 2.2 212}"

SRC_DIR="${SRC_DIR:-$HOME/Desktop/VoiceInk}"
SPARKLE_BIN="${SPARKLE_BIN:-}"
APPCAST_DIR="${APPCAST_DIR:-$HOME/Desktop/MyInk-release}"
BUILT="$HOME/Downloads/VoiceInk.app"
HERE="$(cd "$(dirname "$0")" && pwd)"

echo "→ Версия: $VERSION (build $BUILD)"

# 1. Поднять версию в проекте
PBX="$SRC_DIR/VoiceInk.xcodeproj/project.pbxproj"
[ -f "$PBX" ] || { echo "✗ Не нашёл $PBX (проверь SRC_DIR)"; exit 1; }
sed -i '' -E "s/MARKETING_VERSION = [0-9.]+;/MARKETING_VERSION = $VERSION;/g" "$PBX"
sed -i '' -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $BUILD;/g" "$PBX"
echo "✓ Версия проставлена в project.pbxproj"

# 2. Сборка + стабильная переподпись (через rebuild.sh, без tccutil reset)
( cd "$SRC_DIR" && make local )
"$HERE/rebuild.sh" /Applications/MyInk.app
[ -d "$BUILT" ] || { echo "✗ Нет собранного $BUILT"; exit 1; }

# 3. Упаковать zip (как ждёт Sparkle)
mkdir -p "$APPCAST_DIR"
ZIP="$APPCAST_DIR/MyInk.app.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent /Applications/MyInk.app "$ZIP"
echo "✓ Упаковано: $ZIP"

# 4. Подписать zip + собрать appcast
if [ -n "$SPARKLE_BIN" ] && [ -x "$SPARKLE_BIN/generate_appcast" ]; then
  "$SPARKLE_BIN/generate_appcast" "$APPCAST_DIR"
  echo "✓ appcast.xml сгенерирован в $APPCAST_DIR"
else
  echo "⚠ SPARKLE_BIN не задан или generate_appcast не найден."
  echo "  Найди инструменты Sparkle (см. NOTES.md, раздел 5) и выполни:"
  echo "    SPARKLE_BIN=/путь/к/Sparkle/bin ./release.sh $VERSION $BUILD"
  echo "  либо вручную: \$SPARKLE_BIN/generate_appcast \"$APPCAST_DIR\""
fi

cat <<EOF

──────────────────────────────────────────────────────────────
Осталось выложить (вручную или через gh):
  1) $ZIP  → GitHub Release с тегом v$VERSION:
       gh release create v$VERSION "$ZIP" -R xMinor-1/MyInk -t "MyInk $VERSION"
  2) $APPCAST_DIR/appcast.xml → в GitHub Pages репозитория MyInk
     (чтобы открывался по https://xminor-1.github.io/MyInk/appcast.xml).
     Проверь, что <enclosure url> в appcast указывает на ассет релиза из п.1.
──────────────────────────────────────────────────────────────
EOF
