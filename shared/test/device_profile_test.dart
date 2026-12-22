import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/device_profile.dart';

void main() {
  test('Manufacturer, product code and optional labels from various vendors', () {
    expect(PhoneProfile.hardware('Samsung','SM-S928B'), 'Samsung SM-S928B');
    expect(PhoneProfile.hardware('google','Google Pixel 9'), 'Google Pixel 9');
    expect(PhoneProfile.hardware('unknown','unknown'), isEmpty);
    expect(PhoneProfile.hardware(null,'Xperia 1'), 'Xperia 1');
    expect(PhoneProfile.hardware('realme','RMX3853'),'realme RMX3853');
    expect(PhoneProfile.parse({'name':'Work laptop'}), isNull);
    expect(PhoneProfile.parse({'device':'windows','model':'Android'}), isNull);
    expect(PhoneProfile.parse({'device':'android'})!.model, isEmpty);
  });

  test('Appearance hints cannot load external resources or change peer identity', () {
    for (final data in [42, ['X'], 'a\nspoof', 'a\u202Etxt', 'w'*65]) {
      final result = PhoneProfile.parse({'device':'android','model':data});
      expect(result!.packet(), {'device':'android'});
    }
    final profile = PhoneProfile.parse({'device':'android','model':' Nova  X ',
      'camera':true,'finish':'#ffffff','url':'https://example.invalid','id':'changed'})!;
    expect(profile.packet(), {'device':'android','model':'Nova X'});
  });

  testWidgets('The same default icon is used at every size', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Row(children:[PhoneIcon(size:48), PhoneIcon(size:72)]),
    ));
    final painted = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PhonePainter);
    expect(painted, findsNWidgets(2));
    expect(tester.getSize(painted.first).height, 48);
    expect(tester.getSize(painted.last).height, 72);
    expect(find.byType(Image), findsNothing);
  });
}
