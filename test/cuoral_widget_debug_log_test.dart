import 'package:cuoral_flutter/cuoral_widget.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page =
      'https://js.cuoral.com/mobile.html?key=public-key&email=ada%40example.com';

  test('debug logs leave out the signed-in user token', () {
    final logged = urlForDebugLog(
      Uri.parse('$page#user_token=signed.user.token'),
    );

    expect(logged, page);
    expect(logged, isNot(contains('signed.user.token')));
  });

  test('debug logs leave out the token from the WebView callback address', () {
    final logged = urlForDebugLog(WebUri('$page#user_token=signed.user.token'));

    expect(logged, page);
  });

  test('debug logs keep an address without a token as it is', () {
    expect(urlForDebugLog(Uri.parse(page)), page);
    expect(urlForDebugLog(null), 'null');
  });
}
