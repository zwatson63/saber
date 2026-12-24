# Saber Math fork notes

Personal fork of [Saber](https://github.com/saber-notes/saber) (GPL-3.0) that
resizes selections, converts handwritten maths to equations and works out sums,
all on the device.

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
| `lib/components/canvas/canvas.dart` | Shows answers over the page |
| `lib/components/toolbar/selection_bar.dart` | "Calculate" and "Convert to Math" buttons |
| `lib/components/toolbar/toolbar.dart` | Passes the buttons' callbacks through, the "Calculate as I write" button, and the eraser's options |
| `lib/data/prefs.dart` | Calculator and eraser settings |
| `lib/data/editor/editor_history.dart` | `HistoricResize` and `HistoricReplace` |
| `lib/data/sentry/sentry_init.dart` | Never sends crash reports to Saber's developer |
| `lib/pages/editor/editor.dart` | Handle dragging, undo, and replacing the ink |

## New files

| File | Purpose |
|---|---|
| `lib/math/selection_geometry.dart` | Resizing, with exact undo |
| `lib/math/ink_features.dart` | Prepares strokes for the model (port of InkTeX's MIT-licensed Python) |
| `lib/math/math_recognizer.dart` | Runs the model |
| `lib/math/model_downloader.dart` | Downloads and checks the model |
| `lib/math/convert_to_math_dialog.dart` | Preview and edit dialog |
| `lib/math/calculator.dart` | Scientific calculator that reads LaTeX, with exact fractions |
| `lib/math/sum_reader.dart` | Reads long sums in pieces, so that no numbers are skipped |
| `lib/data/tools/partial_eraser.dart`, `lib/components/toolbar/eraser_bar.dart` | Erases only the parts of strokes that are touched |
| `lib/math/integration.dart` | Definite integrals |
| `lib/math/ink_writer.dart` | Writes answers as pen strokes |
| `lib/math/ink_lines.dart` | Finds handwritten equals signs and the maths beside them |
| `lib/math/live_calculator.dart` | Works out sums as they're written |
| `lib/math/math_answer_overlay.dart` | Draws the faint answers |
| `lib/math/calculate_dialog.dart` | Shows the reading and the answer |
| `test/math/`, `integration_test/` | Tests; the integration test runs the real model |
| `.github/workflows/math-fork.yml` | Builds and tests every push to `math-convert` |

## Releases

Builds pass `UPDATE_CHECK=false`, because Saber's update checker looks for the
official app. To publish a release:

1. On `math-convert`, change `MATH_VERSION` and `RELEASE_NOTES.md`, and wait for
   the tests to pass.
2. In the Actions tab, open **Publish Saber Math** and press **Run workflow**.
   Only a person should do this. The workflow is on the `main` branch.

Releases are signed with a private key kept in the `MATH_SIGNING` Actions
secret (a base64 tar of `math.jks` and `key.properties`). Losing it means users
must reinstall the app to update, so keep a backup. Never commit it.

## The model

`lib/math/math_recognizer.dart` lists the exact model files that were tested.
Its author replaced the file on 24 December 2026 without changing its name,
which broke downloads. The publish workflow keeps a copy in this repo's
releases, with credit and its licence. The author's page is the backup.

InkTeX v4-Mini's weights are CC BY-NC-SA 4.0 (non-commercial). Don't commit them
to this repo or bundle them with the app.
