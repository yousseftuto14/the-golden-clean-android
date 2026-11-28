import 'dart:async';

import 'package:flutter/material.dart';

import 'config.dart';
import 'widgets.dart';

/// Écran de démarrage premium, léger et sans dépendance native supplémentaire.
/// L'APK possède en plus un splash natif Android (voir android/app/src/main/res).
class GoldenSplashScreen extends StatefulWidget {
  final Widget child;

  const GoldenSplashScreen({super.key, required this.child});

  @override
  State<GoldenSplashScreen> createState() => _GoldenSplashScreenState();
}

class _GoldenSplashScreenState extends State<GoldenSplashScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => widget.child),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background(context),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 168,
              height: 168,
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: kGold.withAlpha(70),
                    blurRadius: 36,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Image.asset(
                'assets/brand/icon.png',
                width: 168,
                height: 168,
              ),
            ),
            const SizedBox(height: 28),
            Text(
              AppConfig.appName,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.ink(context),
                fontSize: 27,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Nettoyage propre · rapide · sûr',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.primary(context), fontSize: 14),
            ),
            const SizedBox(height: 34),
            SizedBox(
              width: 150,
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: AppColors.goldLight(context),
                valueColor:
                    AlwaysStoppedAnimation<Color>(AppColors.gold(context)),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Version ${AppConfig.version}',
              style: TextStyle(color: AppColors.ink(context), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
