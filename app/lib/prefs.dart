import 'dart:js_interop';

@JS('getPref')
external JSString getPref(JSString k);
@JS('setPref')
external void setPref(JSString k, JSString v);
@JS('choosePhoto')
external JSPromise<JSString> choosePhoto();
String pref(String k) => getPref(k.toJS).toDart;
void save(String k, String v) => setPref(k.toJS, v.toJS);
Future<String> photo() async => (await choosePhoto().toDart).toDart;

@JS('exportCare')
external void exportCare(JSString value);
void report(String data) => exportCare(data.toJS);
