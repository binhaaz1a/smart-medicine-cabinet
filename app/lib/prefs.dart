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

@JS('readFamilyCode')
external JSPromise<JSString> readFamilyCode();
Future<String> scanInvite() async => (await readFamilyCode().toDart).toDart;

@JS('inviteMatrix')
external JSString _inviteMatrix(JSString code);
List<String> makeInviteMatrix(String code) =>
    _inviteMatrix(code.toJS).toDart.split('\n');
@JS('takeInvite')
external JSString _takeInvite();
@JS('readDeviceCode')
external JSPromise<JSString> _deviceCode();
Future<String> scanDevice() async => (await _deviceCode().toDart).toDart;
String takeInvite() => _takeInvite().toDart;
