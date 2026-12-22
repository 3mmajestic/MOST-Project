import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

void main() {
  test('First offer describes the ordered queue without paths or contents', () {
    final files = [
      PlatformFile(name:'Łódź.jpg',size:14,path:'private/a'),
      PlatformFile(name:'zero.txt',size:0,path:'private/b'),
    ];
    expect(jsonEncode(offerManifest(files, 0)), '[["Łódź.jpg",14],["zero.txt",0]]');
    expect(offerManifest(files, 1), isNull);
    expect(offerManifest([files.first], 0), isNull);
  });

  test('Oversized and invalid manifests fall back to separate decisions', () {
    final short = PlatformFile(name:'ok',size:4);
    final long = PlatformFile(name:'Ł'*160,size:4);
    expect(offerManifest(List.filled(100,short),0), hasLength(100));
    expect(offerManifest(List.filled(101,short),0), isNull);
    expect(offerManifest(List.filled(100,long),0), isNull);
    expect(offerManifest([short,PlatformFile(name:'../x',size:2)],0), isNull);
    expect(offerManifest([short,PlatformFile(name:'big',size:maxFileBytes+1)],0), isNull);
  });

  test('A grant matches only the next entry of the original queue', () {
    final rows = parseManifest([['a',1],['b',2],['c',3]],3,'a',1);
    final grant = QueueConsent(rows,'folder');
    const offer = <String,dynamic>{'repeat':true,'count':3,'index':2};
    for (final fields in <Map<String,dynamic>>[
      {'index':1}, {'index':3}, {'count':4}, {'count':3.0},
      {'index':2.0}, {'repeat':false}, {'manifest':[]},
    ]) {
      expect(grant.advance({...offer,...fields},'b',2),isNull);
    }
    expect(grant.advance(offer,'changed',2),isNull);
    expect(grant.advance(offer,'b',3),isNull);
    final next=grant.advance(offer,'b',2)!;
    expect(next.folder,'folder');
    expect(next.advance(offer,'b',2),isNull);
    final last=next.advance({...offer,'index':3},'c',3)!;
    expect(last.hasNext,isFalse);
    expect(last.advance(offer,'b',2),isNull);
  });

  test('Reject an oversized list even if all individual names are valid', () {
    final name = 'Ł'*160;
    expect(parseManifest(List.filled(100,[name,0]),100,name,0),isEmpty);
  });
}
