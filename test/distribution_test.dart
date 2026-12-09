// Store builds (DISTRIBUTION=msstore / play / appstore) leave updates to the
// store; the default GitHub build keeps its own updater.
import 'package:flutter_test/flutter_test.dart';
import 'package:kelime_okur/online/distribution.dart';

void main() {
  test('the default build is the GitHub one and updates itself', () {
    expect(distribution, 'direct');
    expect(selfUpdates, isTrue);
    expect(rateAppUri(), isNull);
  });

  test('privacy page and support address', () {
    expect(Uri.parse(privacyPolicyUrl).host, 'storilex.github.io');
    expect(supportEmail, contains('@'));
  });
}
