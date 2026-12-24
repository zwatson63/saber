import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/partial_eraser.dart';

/// Chooses between erasing whole strokes, or only the parts that are touched.
class EraserBar extends StatelessWidget {
  const new({super.key, required this.setEraser});

  final ValueChanged<Eraser> setEraser;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      stows.eraserErasesPart,
      stows.partialEraserSize,
    ]),
    builder: (context, _) {
      final erasesPart = stows.eraserErasesPart.value;
      return Padding(
        padding: const .all(4),
        child: Wrap(
          alignment: .center,
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final part in [false, true])
              ChoiceChip(
                label: Text(part ? 'Part of stroke' : 'Whole stroke'),
                selected: erasesPart == part,
                onSelected: (_) {
                  stows.eraserErasesPart.value = part;
                  setEraser(PartialEraser.preferred);
                },
              ),
            if (erasesPart)
              for (final MapEntry(key: name, value: size)
                  in PartialEraser.sizes.entries)
                ChoiceChip(
                  label: Text(name),
                  selected: stows.partialEraserSize.value == size,
                  onSelected: (_) {
                    stows.partialEraserSize.value = size;
                    setEraser(PartialEraser.preferred);
                  },
                ),
          ],
        ),
      );
    },
  );
}
