import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

class _Peer extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.24');
  @override
  void destroy() {}
}

void main() {
  testWidgets('Installer warning replaces batch consent before acceptance', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    final client = _Peer();
    state.update(() {
      state.connection = client;
      state.approval.local = state.approval.remote = true;
      state.sendFrame = (_) async {};
    });
    await state.handleTransfer({
      'type':'offer','name':'zdjęcie.jpg.APK','size':0,
      'hash':'47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=',
      'index':1,'count':2,'repeat':true,'manifest':[['zdjęcie.jpg.APK',0],['b',1]],
    }, client, state.sendFrame!);
    await tester.pumpAndSettle();
    expect(find.textContaining('Plik .apk'), findsOneWidget);
    expect(find.textContaining('Akceptuj wszystkie'), findsNothing);
    expect(find.text('Akceptuj .apk'), findsOneWidget);
    expect(state.incomingFile, isNull);
    state.closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Queue checkbox is opt in and stale actions cannot approve a new offer', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    final client = _Peer();
    final frames = <String>[];
    Future<void> send(Map<String,dynamic> message) async => frames.add(message['type'] as String);
    state.update(() {
      state.connection = client;
      state.approval.local = state.approval.remote = true;
      state.sendFrame = send;
    });
    Future<void> offer() => state.handleTransfer({
      'type':'offer','name':'a','size':0,'hash':'47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=',
      'index':1,'count':2,'repeat':true,'manifest':[['a',0],['b',1]],
    },client,send);
    await offer();
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value,isFalse);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    final accept = tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Akceptuj (2)')).onPressed!;
    expect(frames,isEmpty);
    await tester.ensureVisible(find.text('Odrzuć plik'));
    await tester.tap(find.text('Odrzuć plik'));
    await tester.pumpAndSettle();
    await offer();
    await tester.pumpAndSettle();
    accept();
    expect(frames,['reject']);
    expect(state.acceptGroup,isFalse);
    expect(state.incomingFile,isNull);
    state.closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
