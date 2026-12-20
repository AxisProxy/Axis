import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/server_name_parser.dart';

void main() {
  test('decodes percent-encoded names safely', () {
    expect(ServerNameParser.decodeDisplayName('DE%20Frankfurt'), 'DE Frankfurt');
    expect(ServerNameParser.decodeDisplayName('broken%ZZname'), 'broken%ZZname');
  });

  test('strips flag emoji and bracketed country prefixes', () {
    expect(ServerNameParser.stripCountryPrefix('🇩🇪 Berlin 1'), 'Berlin 1');
    expect(ServerNameParser.stripCountryPrefix('[NL] Amsterdam'), 'Amsterdam');
    expect(ServerNameParser.stripCountryPrefix('US - New York'), 'New York');
    expect(ServerNameParser.stripCountryPrefix('Plain Node'), 'Plain Node');
  });

  test('extracts ISO country code from flag emoji or prefix', () {
    expect(ServerNameParser.extractCountryCode('🇳🇱 Fast'), 'NL');
    expect(ServerNameParser.extractCountryCode('(fi) Helsinki'), 'FI');
    expect(ServerNameParser.extractCountryCode('DE | Frankfurt'), 'DE');
    expect(ServerNameParser.extractCountryCode('LocalNode'), isNull);
  });
}
