# MyInk — пересборка из исходников

Полный рецепт, как собрать MyInk заново и выпустить обновление, которое
само «постучится» к пользователям.

## Требования
- macOS 14.4+
- **Xcode** (полный, из App Store — не только Command Line Tools)
- `cmake` (`brew install cmake`)
- git

## 1. Исходники (важно: фиксированная версия!)
`changes.patch` сделан против **конкретного** коммита VoiceInk и к другим
версиям не приложится (upstream постоянно меняет структуру UI). Поэтому
клонируем и переключаемся ровно на этот коммит:

```bash
git clone https://github.com/Beingpax/VoiceInk.git
cd VoiceInk
git checkout d0f9511        # база, под которую сделан changes.patch
```

> Захочешь обновиться до более свежего VoiceInk — патч придётся
> пересобрать заново против нового коммита (см. раздел «Как обновлять патч»).

## 2. Применить изменения MyInk
В этой папке лежит `changes.patch`:
```bash
git apply /путь/к/changes.patch
git status     # убедись, что применилось без ошибок
```
Что он делает:
- **Физически вырезает всю оплату.** Удалены файлы `PolarService.swift`
  (сервер активации), `LicenseManager.swift` (хранение триала/лицензии),
  `Obfuscator.swift`, экраны `LicenseView.swift` / `LicenseManagementView.swift`,
  плашка `TrialMessageView.swift`, промо `DashboardPromotionsSection.swift`,
  онбординг-экран лицензии. `LicenseViewModel` сведён к заглушке «всегда
  лицензировано». Сообщение «trial has ended» больше не подмешивается в
  надиктованный текст ([TranscriptionDelivery.swift]). Вкладка «VoiceInk Pro»
  убрана из бокового меню.
- **Переключает авто-апдейт (Sparkle) на наш фид** в `Info.plist`:
  `SUFeedURL → https://xminor-1.github.io/MyInk/appcast.xml`. Публичный ключ
  заменён на плейсхолдер `REPLACE_WITH_YOUR_SPARKLE_PUBLIC_KEY` — его надо
  подставить (раздел 5). **Это главное:** в оригинале фид указывал на сервер
  автора VoiceInk, и установленные копии тихо самообновлялись обратно в
  платный VoiceInk. Теперь обновления приходят только от нас.
- **Переименовывает в MyInk** (`INFOPLIST_KEY_CFBundleDisplayName` в
  `project.pbxproj` + `CFBundleDisplayName` в `Info.plist`). `PRODUCT_NAME`
  и `PRODUCT_BUNDLE_IDENTIFIER` (`com.prakashjoshipax.VoiceInk`) НЕ трогаем —
  на bundle id завязаны TCC-права и установка обновления «на месте».
- **Поднимает версию** до `2.1` (build `210`), чтобы Sparkle считал сборку
  новее установленных. При каждом следующем релизе версию надо повышать.

> ⚠️ Иконку-лису патч НЕ ставит (в патче нет бинарных PNG). Если нужна лиса —
> положи свои PNG в `VoiceInk/Assets.xcassets/AppIcon.appiconset/` перед сборкой.

## 3. whisper.xcframework (только macOS)
Штатный `build-xcframework.sh` собирает под ВСЕ платформы (iOS/tvOS/visionOS) —
упадёт, если стоит только macOS SDK. Используй урезанный
`build-xcframework-macos.sh` из этой папки:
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
Готовый апп: `~/Downloads/VoiceInk.app` (внутри он уже называется MyInk).

## 5. Sparkle: ключи подписи обновлений (ОДИН раз)
Чтобы Sparkle принял наше обновление, `.zip` подписывается приватным
EdDSA-ключом, а соответствующий публичный ключ зашивается в `Info.plist`.

Инструменты Sparkle лежат в собранных артефактах SPM, например:
`~/Library/Developer/Xcode/DerivedData/VoiceInk-*/SourcePackages/artifacts/sparkle/Sparkle/bin/`
(там `generate_keys`, `sign_update`, `generate_appcast`).

```bash
# 1) сгенерировать пару ключей (приватный ляжет в Keychain)
./generate_keys

# 2) посмотреть ПУБЛИЧНЫЙ ключ
./generate_keys -p
# → строка вида  abc123...=   — это и есть SUPublicEDKey
```
Подставь публичный ключ вместо `REPLACE_WITH_YOUR_SPARKLE_PUBLIC_KEY` в
`VoiceInk/Info.plist` (или прямо в патче) и **пересобери** (раздел 4).
Приватный ключ хранится в Keychain — не теряй его, иначе не сможешь
выпускать обновления, которые примут уже установленные копии.

## 6. Установка + стабильная подпись (codesign)
```bash
rm -rf /Applications/MyInk.app
cp -R ~/Downloads/VoiceInk.app /Applications/MyInk.app
```

**Важно про права (TCC):** ad-hoc подпись `make local` нестабильна — права
слетают при каждой пересборке (меняется cdhash). Решение — стабильный
самоподписанный сертификат.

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

## 7. Релиз с авто-апдейтом (каждая новая версия)
Кратко (подробнее — в `release.sh`):
1. Подними версию в `project.pbxproj`: `MARKETING_VERSION` и
   `CURRENT_PROJECT_VERSION` (build должен расти монотонно).
2. Собери (`make local`) и подпиши codesign-сертификатом (раздел 6).
3. Упакуй: `ditto -c -k --sequesterRsrc --keepParent MyInk.app MyInk.app.zip`.
4. Подпиши zip и собери appcast:
   ```bash
   ./generate_appcast /путь/к/папке-с-zip/
   ```
   `generate_appcast` сам подпишет архивы, прочитает версию из Info.plist и
   создаст/обновит `appcast.xml`. (Шаблон item — в `appcast-template.xml`.)
5. Выложи:
   - `MyInk.app.zip` → в **GitHub Release** (тег = версия).
   - `appcast.xml` → в **GitHub Pages** репозитория MyInk, чтобы он открывался
     по `https://xminor-1.github.io/MyInk/appcast.xml`. URL `<enclosure>` в
     appcast должен указывать на ассет релиза.
6. Готово. Установленные копии (начиная с версии 2.1, где зашит наш фид)
   проверяют фид каждые 4 часа и сами предложат обновиться.

> Уже розданные **старые** копии MyInk указывают на чужой фид (beingpax) —
> их этим не догнать, нужна ручная переустановка (см. `INSTALL-FOR-CLAUDE.md`).
> Зато все новые установки дальше обновляются автоматически от нас.

## 8. Первый запуск
```bash
open /Applications/MyInk.app
```
Выдать: **Микрофон**, **Универсальный доступ**, **Мониторинг ввода** → перезапустить.
(У микрофона нет кнопки «+» — апп вносится в список сам после запроса. Мониторинг
ввода нужен из-за модификатор-only хоткея ⌥ Option, который ловится через CGEventTap.)

## Как обновлять патч (если меняется версия VoiceInk)
1. `git clone` upstream, `git checkout <новый-коммит>`.
2. Применить старый `changes.patch`; если не лёг — внести правки руками
   (ориентиры: `LicenseViewModel`, `PolarService`, `LicenseManager`, enum
   `ViewType`/`OnboardingStage` с кейсом `.license`, `Info.plist` Sparkle-ключи).
3. `git add -A && git diff --cached <коммит> > changes.patch` и поменять
   номер коммита в разделе 1.

---
*Эти заметки и сам проект собраны с помощью Claude Code.*
