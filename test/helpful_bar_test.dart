import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/screens/experience_details_screen.dart';
import 'package:navcheckr_app/theme/app_theme.dart';

// Host with the REAL app theme so the global outlinedButtonTheme
// (minimumSize: Size.fromHeight(52) == infinite min-width) is active — this is
// what triggered the original "BoxConstraints forces an infinite width".
Widget _host(Widget child, {TextScaler? textScaler}) {
  final body = SingleChildScrollView(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: textScaler == null
          ? body
          : MediaQuery(
              data: MediaQueryData(textScaler: textScaler),
              child: body,
            ),
    ),
  );
}

void main() {
  testWidgets('lays out under the app theme with no layout exception', (t) async {
    await t.pumpWidget(_host(HelpfulBar(
      countStream: Stream.value(3),
      markedStream: Stream.value(false),
      onToggle: () async {},
      isGuest: false,
    )));
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
    expect(find.text('Helpful · 3'), findsOneWidget);

    // Sizes to its content — does NOT stretch across the page.
    final width = t.getSize(find.byType(OutlinedButton)).width;
    expect(width, greaterThan(0));
    expect(width, lessThan(400));
  });

  testWidgets('toggles via onToggle when signed in', (t) async {
    var toggled = false;
    await t.pumpWidget(_host(HelpfulBar(
      countStream: Stream.value(0),
      markedStream: Stream.value(false),
      onToggle: () async => toggled = true,
      isGuest: false,
    )));
    await t.pumpAndSettle();

    await t.tap(find.byType(OutlinedButton));
    await t.pump();
    expect(toggled, isTrue);
  });

  testWidgets('owner sees a non-interactive "Your experience" label', (t) async {
    var toggled = false;
    await t.pumpWidget(_host(HelpfulBar(
      countStream: Stream.value(5),
      markedStream: Stream.value(false),
      onToggle: () async => toggled = true,
      isGuest: false,
      isOwner: true,
    )));
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
    expect(find.text('Your experience · 5 helpful'), findsOneWidget);
    // Owners cannot toggle their own — no interactive button rendered.
    expect(find.byType(OutlinedButton), findsNothing);
    expect(toggled, isFalse);
  });

  testWidgets('marked state shows the filled icon + count', (t) async {
    await t.pumpWidget(_host(HelpfulBar(
      countStream: Stream.value(7),
      markedStream: Stream.value(true),
      onToggle: () async {},
      isGuest: false,
    )));
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
    expect(find.text('Helpful · 7'), findsOneWidget);
    expect(find.byIcon(Icons.thumb_up), findsOneWidget);
  });

  testWidgets('survives 2x text scaling without overflow/exception', (t) async {
    await t.pumpWidget(_host(
      HelpfulBar(
        countStream: Stream.value(12),
        markedStream: Stream.value(false),
        onToggle: () async {},
        isGuest: false,
      ),
      textScaler: const TextScaler.linear(2.0),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.textContaining('Helpful'), findsOneWidget);
  });
}
