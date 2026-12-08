// Banner ads are for phones and tablets only: on desktop and in tests the
// slot takes no space and the ad SDK is never called.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/ads/ads.dart';

void main() {
  test('ads are off on desktop and in tests', () {
    expect(Ads.enabled, isFalse);
    // start() must not touch the SDK here (it would throw without a plugin).
    Ads.start();
    expect(Ads.ready.value, isFalse);
  });

  testWidgets('the slot takes no space when ads are off', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          SizedBox(key: ValueKey('above'), height: 40),
          AdSlot(),
          SizedBox(key: ValueKey('below'), height: 40),
        ]),
      ),
    ));
    expect(find.byKey(const ValueKey('ad-slot')), findsNothing);
    final above = tester.getBottomLeft(find.byKey(const ValueKey('above')));
    final below = tester.getTopLeft(find.byKey(const ValueKey('below')));
    expect(below.dy, above.dy);
  });
}
