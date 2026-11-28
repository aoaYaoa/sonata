import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solara_flutter/presentation/settings/settings_screen.dart';

void main() {
  testWidgets('About displays the installed version and build number', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sonata',
      packageName: 'com.uonoe.solara',
      version: '2.3.4',
      buildNumber: '207',
      buildSignature: '',
    );

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SettingsScreen())),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('关于'));
    await tester.pumpAndSettle();

    expect(find.text('版本 2.3.4 · 构建 207'), findsOneWidget);
  });
}
