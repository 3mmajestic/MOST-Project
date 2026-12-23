import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/device_profile.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _phoneTiles = find.byWidgetPredicate((w) => w is LineIcon && w.glyph == Glyph.phone);

void main() {
  test('QR format matches Android and excludes non-local destinations', () {
    for (final ip in ['192.168.1.4','10.1.2.3','172.31.0.4','169.254.1.2']) {
      expect(pairingQr(ip),'most://connect/$ip');
    }
    for (final ip in ['127.0.0.1','::1','example.org','172.32.0.1','1.1.1.1','10.0.0.1:99']) {
      expect(pairingQr(ip),isNull);
    }
  });

  testWidgets('Profiles with identical names stay separate and expire with peer IDs', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.update(() {
      state.rememberPeer('a','Phone','192.168.1.2',{'device':'android','model':'Pixel 9','camera':'bar'});
      state.rememberPeer('b','Phone','192.168.1.3',{'device':'android','model':'Samsung SM-A35'});
      state.rememberPeer('c','Work','192.168.1.4',{});
      state.rememberPeer('d','Tablet','192.168.1.5',{'device':'android'});
    });
    await tester.pumpAndSettle();
    expect(_phoneTiles,findsNWidgets(3));
    expect(find.text('Nowe, Pixel 9'),findsOneWidget);
    expect(find.text('Nowe, Samsung SM-A35'),findsOneWidget);
    expect(find.text('Nowe'),findsNWidgets(2));
    expect(state.connection,isNull);
    state.update(() {
      state.rememberPeer('a','Phone','192.168.1.2',{'device':'android'});
      state.rememberPeer('b','Phone','192.168.1.3',{'device':'windows'});
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('Pixel 9'),findsNothing);
    expect(state.phones.containsKey('b'),isFalse);
    state.expirePeers(DateTime.now().add(const Duration(seconds:15)));
    expect(state.phones,isEmpty);
    expect(state.peers,isEmpty);
    expect(tester.takeException(),isNull);
  });

  testWidgets('A silent device leaves after 8 s, a goodbye removes it at once', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    final now = DateTime.now();
    state.update(() {
      state.rememberPeer('a','Phone','192.168.1.2',{'device':'android','model':'Pixel 9'});
      state.rememberPeer('b','Laptop','192.168.1.3',{});
      state.selectedPeer = 'b';
    });
    expect(state.expirePeers(now.add(const Duration(seconds: 7))), isFalse);
    expect(state.peers.length, 2);
    state.update(() => state.forgetPeer('b'));
    expect(state.peers.keys, ['a']);
    expect(state.selectedPeer, isNull);
    expect(state.expirePeers(now.add(const Duration(seconds: 9))), isTrue);
    expect(state.peers, isEmpty);
    expect(state.phones, isEmpty);
    final bye = jsonDecode(utf8.decode(state.discoveryPacket('bye')));
    expect(bye['kind'], 'bye');
    expect(bye['protocol'], 'most-discovery-1');
  });

  testWidgets('Retire old local thumbnails without changing model discovery', (tester) async {
    SharedPreferences.setMockInitialValues({
      'modelPictures': <String>['old local thumbnail'], 'deviceName':'Laptop',
    });
    final store = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences:store));
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.update(() => state.rememberPeer('a','Phone','192.168.1.4',{
      'device':'android','model':'Xperia 10','finish':'green','camera':'stack',
    }));
    await tester.pumpAndSettle();
    expect(store.containsKey('modelPictures'),isFalse);
    expect(store.getString('deviceName'),'Laptop');
    expect(_phoneTiles,findsOneWidget);
    expect(find.byIcon(Icons.add_a_photo_outlined),findsNothing);
    expect(find.text('Nowe, Xperia 10'),findsOneWidget);
    final raw=utf8.decode(state.discoveryPacket('reply'));
    expect(jsonDecode(raw)['device'],'windows');
    expect(raw,isNot(contains('Xperia')));
    expect(state.recent,isEmpty);
  });
}
