# threaddeck-ios

Нативное iOS-приложение ThreadDeck (`uk.vladisdoing.threaddeck` / `uk.vladisdoing.threaddeck.widget`, iOS 18+) — Lock Screen Live Activities и Dynamic Island монитор активных агентских тредов BB через `https://relay.vladisdoing.uk`.

## Проверка и сборка
- `./verify` — локальная верификация протокола v2 (`AgentBoardAttributes`), `project.yml`, готовности Xcode Cloud (`ci_scripts/ci_post_clone.sh` + `ThreadDeck.xcodeproj`) и структуры проекта.
- Основной CI и TestFlight: **Apple Xcode Cloud** (25 ч/мес бесплатно, автоматическая подпись `CODE_SIGN_STYLE: Automatic`, Latest Release Xcode 27.3 / SDK ≥ 27.1; `ci_scripts/ci_post_clone.sh` перегенерирует `ThreadDeck.xcodeproj` из `project.yml` после клона). Резервный ручной CI: `.github/workflows/testflight.yml` (`workflow_dispatch`, `xcode-27` / Xcode 27.1).
- Протокол v2 (`AgentBoardAttributes`, пустой `attributes: {}`, `decodeIfPresent`) заморожен — не ломать обратную совместимость с `threaddeck-relay` и `bb-plugin-threaddeck`.
- Нельзя: коммитить ключи/профили подписи Apple и секреты сопряжения.
