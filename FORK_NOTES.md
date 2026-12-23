# Saber Math fork notes

Personal fork of [Saber](https://github.com/saber-notes/saber) (GPL-3.0).

## Upstream files touched

| File | Why |
|---|---|
| `android/app/build.gradle.kts` | Own `applicationId`, so it installs beside stock Saber |
| `android/app/src/main/AndroidManifest.xml` | Matching clipboard provider authority, and the app name |

## New files

| File | Purpose |
|---|---|
| `.github/workflows/math-fork.yml` | Builds the APK on every push to `math-convert` |
