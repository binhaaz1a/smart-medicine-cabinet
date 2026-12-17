import 'dart:js_interop';

@JS('cabinetPush')
external JSPromise<JSString> requestPush(JSBoolean enable);
Future<String> push(bool enabled) async =>
    (await requestPush(enabled.toJS).toDart).toDart;
