import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solara_flutter/domain/models/music_source.dart';
import 'package:solara_flutter/presentation/widgets/source_picker.dart';

void main() {
  testWidgets('selecting a source closes the sheet and updates its selection', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var source = 'netease';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder:
                (context, setState) => SourcePill(
                  label: MusicSource.shortLabel(source),
                  onTap:
                      () => showSourceSheet(
                        context,
                        current: source,
                        onSelected: (value) => setState(() => source = value),
                      ),
                ),
          ),
        ),
      ),
    );

    final pill = find.byType(SourcePill);
    final sheetTitle = find.text('选择音源');
    final qqOption = find.widgetWithText(InkWell, 'QQ');

    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(sheetTitle, findsOneWidget);

    await tester.tap(qqOption);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(SourcePill, 'QQ'), findsOneWidget);
    expect(sheetTitle, findsNothing);

    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: qqOption, matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
  });
}
