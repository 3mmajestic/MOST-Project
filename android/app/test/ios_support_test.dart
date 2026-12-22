import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// iPhone discovery asks each address of the home network directly.
void main() {
  test('The neighbours are the /24 of each local address, without this phone', () {
    final hosts = neighbourAddresses(['192.168.1.20', '100.70.1.2', '8.8.8.8']);
    expect(hosts, hasLength(253));
    expect(hosts, containsAll(['192.168.1.1', '192.168.1.254']));
    expect(hosts, isNot(contains('192.168.1.20')));
    expect(hosts, isNot(contains('192.168.1.255')));
    expect(neighbourAddresses(const []), isEmpty);
  });
}
