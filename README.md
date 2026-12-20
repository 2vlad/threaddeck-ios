# ThreadDeck for iOS

Live Coding Agent Monitor — Lock Screen Live Activities and Dynamic Island companion app (iOS 18+).

- **Bundle ID:** `uk.vladisdoing.threaddeck` / `uk.vladisdoing.threaddeck.widget`
- **URL Scheme:** `threaddeck://pair?secret=...` and `threaddeck://thread/<id>`
- **Protocol:** Frozen Protocol v2 (`AgentBoardAttributes`, empty static `attributes: {}`, `decodeIfPresent` forward-compatibility, native iOS 18 `.offset` timers, `frozenAt` + `context.isStale` offline guard)
- **Relay:** `https://relay.vladisdoing.uk`

## Verification

```bash
./verify
```
