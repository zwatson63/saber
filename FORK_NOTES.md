# Saber Math fork notes

Personal fork of [Saber](https://github.com/saber-notes/saber) (GPL-3.0) that
resizes selections and converts handwritten maths to equations on the device.

To merge upstream updates: `git fetch upstream && git merge upstream/main`.

## Upstream files touched

| File | Why |
|---|---|
| `android/app/build.gradle.kts` | Own `applicationId`, so it installs beside stock Saber |
| `android/app/src/main/AndroidManifest.xml` | Matching clipboard provider authority, and the app name |
| `android/app/proguard-rules.pro` | Keeps ONNX Runtime's classes in release builds |
| `README.md` | Says that this is an unofficial fork |
| `pubspec.yaml` | `flutter_math_fork` and `flutter_onnxruntime` |
| `lib/components/canvas/_canvas_painter.dart` | Draws the resize handle |
| `lib/components/toolbar/selection_bar.dart` | "Convert to Math" button |
| `lib/components/toolbar/toolbar.dart` | Passes the button's callback through |
| `lib/data/editor/editor_history.dart` | `HistoricResize` and `HistoricReplace` |
| `lib/pages/editor/editor.dart` | Handle dragging, undo, and replacing the ink |

## New files

| File | Purpose |
|---|---|
| `lib/math/selection_geometry.dart` | Resizing, with exact undo |
| `lib/math/ink_features.dart` | Prepares strokes for the model (port of InkTeX's MIT-licensed Python) |
| `lib/math/math_recognizer.dart` | Downloads and runs the model |
| `lib/math/convert_to_math_dialog.dart` | Preview and edit dialog |
| `test/math/`, `integration_test/` | Tests; the integration test runs the real model |
| `.github/workflows/math-fork.yml` | Builds and tests every push to `math-convert` |

## Model licence

InkTeX v4-Mini's weights are CC BY-NC-SA 4.0 (non-commercial). They are
downloaded on first use and must not be committed to this repo or bundled.
