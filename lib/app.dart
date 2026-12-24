import 'package:flutter/material.dart';

import 'ui/home_page.dart';

class ApkMarketUploaderApp extends StatelessWidget {
  const ApkMarketUploaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'APK 市场上传',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2962FF)),
        useMaterial3: true,
        visualDensity: VisualDensity.comfortable,
      ),
      home: const HomePage(),
    );
  }
}
