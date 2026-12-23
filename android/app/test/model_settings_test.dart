import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Model stays private until explicit save, persists and can be hidden again', (tester) async {
    SharedPreferences.setMockInitialValues({'deviceName':'Mój telefon'});
    await tester.pumpWidget(const MostApp());
    await tester.pumpAndSettle();
    MostHomeState state() => tester.state<MostHomeState>(find.byType(MostHome));
    Map packet(String kind) => jsonDecode(utf8.decode(state().discoveryPacket(kind))) as Map;
    expect(packet('hello').containsKey('model'),isFalse);
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Model telefonu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Model telefonu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Sony Xperia 10');
    expect(packet('reply').containsKey('model'),isFalse);
    await tester.ensureVisible(find.text('Zapisz model'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zapisz model'));
    await tester.pumpAndSettle();
    expect(packet('hello')['model'],'Sony Xperia 10');
    expect(packet('hello').keys,isNot(contains('camera')));
    expect(packet('reply').keys,isNot(contains('finish')));
    expect(packet('hello')['name'],'Mój telefon');
    expect(state().discoveryPacket('hello').length,lessThan(1024));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const MostApp());
    await tester.pumpAndSettle();
    expect(packet('reply')['model'],'Sony Xperia 10');
    await state().saveProfile(false,state().profile);
    for(final kind in ['hello','reply']) {
      final data=packet(kind);
      expect(data['device'],'android');
      expect(data.keys, isNot(contains('model')));
      expect(data.keys, isNot(contains('camera')));
      expect(data.keys, isNot(contains('finish')));
    }
  });

  testWidgets('Older profiles keep the saved model without publishing appearance', (tester) async {
    SharedPreferences.setMockInitialValues({
      'phoneProfile': jsonEncode({'device':'android','enabled':true,'model':'Moto G',
        'camera':'pair','finish':'gold'}),
    });
    await tester.pumpWidget(const MostApp());
    await tester.pumpAndSettle();
    final state=tester.state<MostHomeState>(find.byType(MostHome));
    final data=jsonDecode(utf8.decode(state.discoveryPacket('reply'))) as Map;
    expect(data['model'],'Moto G');
    expect(data.keys,isNot(contains('camera')));
    expect(data.keys,isNot(contains('finish')));
    expect(state.shareModel,isTrue);
  });
}
