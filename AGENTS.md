# threaddeck-ios

Нативное iOS-приложение ThreadDeck (`uk.vladisdoing.threaddeck` / `uk.vladisdoing.threaddeck.widget`, iOS 18+) — Lock Screen Live Activities и Dynamic Island монитор активных агентских тредов BB через `https://relay.vladisdoing.uk`.

## Проверка и сборка
- `./verify` — локальная верификация протокола v2 (`AgentBoardAttributes`), `project.yml`, `codemagic.yaml`, `ThreadDeck.xcodeproj` и структуры проекта.
- Основной CI и TestFlight: **домашний Mac mini (`mini`, M4 10 ядер, macOS 26.6.2)** — `./scripts/mini-build.sh [testflight|sign_only|compile|doctor]` (синк через `rsync`, локальный `~/ios-ci/build.sh` с авто-номером билда, эфемерным keychain и профилями из ASC API). Запасные: Codemagic (`codemagic.yaml`), Apple Xcode Cloud (`ci_scripts/ci_post_clone.sh`) и ручной GitHub Actions (`.github/workflows/testflight.yml`).
- Протокол v2 (`AgentBoardAttributes`, пустой `attributes: {}`, `decodeIfPresent`) заморожен — не ломать обратную совместимость с `threaddeck-relay` и `bb-plugin-threaddeck`.
- Нельзя: коммитить ключи/профили подписи Apple и секреты сопряжения.
