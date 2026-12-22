# threaddeck-ios

Нативное iOS-приложение ThreadDeck (`uk.vladisdoing.threaddeck` / `uk.vladisdoing.threaddeck.widget`, iOS 18+) — Lock Screen Live Activities и Dynamic Island монитор активных агентских тредов BB через `https://relay.vladisdoing.uk`.

## Проверка и сборка
- `./verify` — локальная верификация протокола v2 (`AgentBoardAttributes`), `project.yml` и структуры проекта.
- Сборка и TestFlight: GitHub Actions `.github/workflows/testflight.yml` (`xcode-27` / Xcode 27.1, SDK ≥ 27.1 для нативного full-screen iPhone Duo; запуск вручную `workflow_dispatch` или по тегу `v*`).
- Протокол v2 (`AgentBoardAttributes`, пустой `attributes: {}`, `decodeIfPresent`) заморожен — не ломать обратную совместимость с `threaddeck-relay` и `bb-plugin-threaddeck`.
- Нельзя: коммитить ключи/профили подписи Apple и секреты сопряжения.
