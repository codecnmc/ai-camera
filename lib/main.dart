import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'home_page.dart';
import 'pose_library.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  // 先合并本地改动，避免刚启动时误选已删除的模板。
  if (!kIsWeb) await PosePreset.load().catchError((_) {});
  runApp(const SmartPhotoApp());
  if (!kIsWeb &&
      {
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform)) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await const MethodChannel(
          'app.smartphoto/gallery',
        ).invokeMethod<void>('startupPermission');
      } on PlatformException {
        // 授权不可用时仍可拍照，用户可在相机页重试。
      }
    });
  }
}

class SmartPhotoApp extends StatelessWidget {
  const SmartPhotoApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '樱咔',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: 'PreviewChinese',
      brightness: Brightness.light,
      colorSchemeSeed: photoRose,
      scaffoldBackgroundColor: const Color(0xFFFFF8F8),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFFFF8F8),
        foregroundColor: Color(0xFF3B3034),
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: const TextStyle(color: Color(0xFF725A65)),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    ),
    builder: (context, child) =>
        kIsWeb ? Center(child: SizedBox(width: 430, child: child)) : child!,
    home: const HomePage(),
  );
}
