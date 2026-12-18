import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_cabinet_app/main.dart';
void main(){
 testWidgets('Render the invitation for camera checks',(tester)async{
 final rows=File(Platform.environment['QR_ROWS']!).readAsLinesSync();
 final key=GlobalKey();
 await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(child:RepaintBoundary(key:key,child:SizedBox.square(dimension:294,child:CustomPaint(painter:InvitePainter(rows))))))));
 await tester.runAsync(()async{
 final image=await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
 final data=await image.toByteData(format:ui.ImageByteFormat.png);
 File(Platform.environment['QR_SCREEN']!).writeAsBytesSync(data!.buffer.asUint8List());
 });
 },skip:Platform.environment['QR_ROWS']==null);
}
