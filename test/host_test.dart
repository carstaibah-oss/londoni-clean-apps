import 'package:flutter_test/flutter_test.dart';
import 'package:londoni_clean_apps/api.dart';

void main() {
  test('cleanHost', () {
    expect(Api.cleanHost('example.com'), 'example.com');
    expect(Api.cleanHost('https://www.Example.com/'), 'www.example.com');
    expect(Api.cleanHost('https://example.com/wp/in/abcdefabcdefabcdefabcdefabcdefab'), 'example.com/wp');
    expect(Api.cleanHost('https://clean.londoni.co.uk/in/x'), 'clean.londoni.co.uk');
    expect(Api.cleanHost('example.com/board'), 'example.com');
    expect(Api.cleanHost('hello'), isNull);
    expect(Api.linkCode('Login: https://example.com/in/abcdefabcdefabcdefabcdefabcdefab thanks'), 'abcdefabcdefabcdefabcdefabcdefab');
    expect(Api.apiUri('example.com/wp', 'cfg').toString(), 'https://example.com/wp/wp-json/lc/v1/cfg');
    expect(Api.apiUri('clean.londoni.co.uk', 'cfg').toString(), 'https://clean.londoni.co.uk/wp-json/lc/v1/cfg');
  });
}
