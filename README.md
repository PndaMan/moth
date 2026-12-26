# Moth

An iPhone bug recorder: it films any app, records your voice from the first tap, and sends the bug to a private repository.

```
xcodegen generate && open Moth.xcodeproj
swift test --package-path Packages/MothCore   # also runs on Linux
```

| Path | What |
|---|---|
| `App` | The app: `Capture` records, `Screens` shows |
| `Broadcast` | The ReplayKit extension that films the screen on iOS 26 |
| `Controls` | The Control Center button and the Live Activity |
| `Packages/MothCore` | Models, secret hiding, GitHub, edit maths |
| `Packages/MothKit` | Goes into the apps being recorded, for their logs and network calls |
