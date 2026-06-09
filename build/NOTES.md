# MyInk — пересборка из исходников

Полный рецепт, как собрать MyInk заново (например, чтобы обновиться до свежей версии VoiceInk или поменять что-то ещё).

## Требования
- macOS 14.4+
- **Xcode** (полный, из App Store — не только Command Line Tools)
- `cmake` (`brew install cmake`)
- git

## 1. Исходники
```bash
git clone https://github.com/Beingpax/VoiceInk.git
cd VoiceInk
```

## 2. Применить изменения MyInk
В этой папке лежит `changes.patch` — мои правки против upstream:
```bash
git apply /путь/к/changes.patch
```
Что он делает:
- **Прячет из UI** словарь, Power Mode, облако, вкладку Pro
  (`ContentView.swift`, `ModelManagementView.swift`, `SettingsView.swift` — enum-кейсы НЕ удаляются, только исключаются из видимого списка, поэтому сборка остаётся зелёной).
- **Переименовывает в MyInk** (`INFOPLIST_KEY_CFBundleDisplayName` в `project.pbxproj` + `CFBundleDisplayName` в `Info.plist`). `PRODUCT_NAME` остаётся `VoiceInk` — иначе ломается Makefile/scheme.
- **Иконка-лиса** (PNG в `Assets.xcassets/AppIcon.appiconset/`).

> Триал/лицензию править НЕ нужно: `make local` собирает с флагом `LOCAL_BUILD`, при котором лицензия всегда активна. Платный nag физически недостижим в local-сборке.

## 3. whisper.xcframework (только macOS)
Штатный `build-xcframework.sh` собирает под ВСЕ платформы (iOS/tvOS/visionOS) — упадёт, если стоит только macOS SDK. Используй урезанный `build-xcframework-macos.sh` из этой папки:
```bash
mkdir -p ~/VoiceInk-Dependencies && cd ~/VoiceInk-Dependencies
git clone https://github.com/ggerganov/whisper.cpp.git
cp /путь/к/build-xcframework-macos.sh whisper.cpp/
cd whisper.cpp && ./build-xcframework-macos.sh
```
Результат: `~/VoiceInk-Dependencies/whisper.cpp/build-apple/whisper.xcframework`.
`make local` увидит его и пропустит этот шаг.

## 4. Сборка
```bash
cd /путь/к/VoiceInk
make local        # ad-hoc сборка, Apple Developer аккаунт НЕ нужен
```
Готовый апп: `~/Downloads/VoiceInk.app`.

## 5. Установка + стабильная подпись
```bash
rm -rf /Applications/MyInk.app
cp -R ~/Downloads/VoiceInk.app /Applications/MyInk.app
```

**Важно про права (TCC):** ad-hoc подпись `make local` нестабильна — микрофонный запрос молча не срабатывает, а права слетают при каждой пересборке (меняется cdhash). Решение — стабильный самоподписанный сертификат.

Создать сертификат один раз:
```bash
openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 3650 -nodes \
  -subj "/CN=MyInk Local Signing" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning"
# legacy p12 (иначе новый macOS ругается «MAC verification failed»)
openssl pkcs12 -export -legacy -inkey key.pem -in cert.pem -out myink.p12 -passout pass:myinkpass -name "MyInk Local Signing"
security import myink.p12 -k ~/Library/Keychains/login.keychain-db -P myinkpass -A -T /usr/bin/codesign
```
Затем после КАЖДОЙ установки переподписывать (`resign-myink.sh` из этой папки):
```bash
codesign --force --deep -s "MyInk Local Signing" --entitlements myink-ent.plist /Applications/MyInk.app
```
Сертификат недоверенный (это норм для локального ненотаризованного аппа) — codesign всё равно подписывает, и подпись «satisfies Designated Requirement», чего TCC достаточно.

## 6. Первый запуск
```bash
open /Applications/MyInk.app
```
Выдать: **Микрофон**, **Универсальный доступ**, **Мониторинг ввода** → перезапустить.
(У микрофона нет кнопки «+» — апп вносится в список сам после запроса. Мониторинг ввода нужен из-за модификатор-only хоткея ⌥ Option, который ловится через CGEventTap.)

---
*Эти заметки и сам проект собраны с помощью Claude Code.*
