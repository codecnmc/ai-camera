import 'package:flutter/foundation.dart';

// 仅 debug 使用；USB 真机通过 adb reverse 访问电脑回环地址。
const developmentServiceEnabled =
    kDebugMode && bool.fromEnvironment('SMARTPHOTO_DEV_SERVICE');
const developmentServiceUrl = String.fromEnvironment(
  'SMARTPHOTO_DEV_URL',
  defaultValue: 'http://127.0.0.1:8787',
);
