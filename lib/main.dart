import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/home_screen.dart';
import 'widgets/global_mini_pip_overlay.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF0c0f16),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const AnimeHubApp());
}

class AnimeHubApp extends StatelessWidget {
  const AnimeHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AnimeHub',
      debugShowCheckedModeBanner: false,
      navigatorKey: appNavigatorKey,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0c0f16),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFf4b41a),
          secondary: Color(0xFFf4b41a),
          surface: Color(0xFF141923),
          background: Color(0xFF0c0f16),
        ),
        fontFamily: 'Inter',
      ),
      builder: (context, child) {
        return Stack(
          children: [
            if (child != null) child,
            GlobalMiniPipOverlay(navigatorKey: appNavigatorKey),
          ],
        );
      },
      home: const HomeScreen(),
    );
  }
}
