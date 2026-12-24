import 'package:flutter/material.dart';

import 'ui/home_page.dart';
import 'ui/theme.dart';

class ApkMarketUploaderApp extends StatelessWidget {
  const ApkMarketUploaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'APK 发布台',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const HomePage(),
    );
  }
}
