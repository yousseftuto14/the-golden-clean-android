import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'i18n.dart';
import 'ui_kit.dart';

/// Vue de secours lisible : jamais d'écran blanc ni de zone transparente.
/// Le détail technique reste dans les logs (aucune erreur n'est masquée).
class ErrorFallbackView extends StatelessWidget {
  final String message;
  final String? detail;
  final VoidCallback? onRetry;

  const ErrorFallbackView({
    super.key,
    required this.message,
    this.detail,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    return Directionality(
      textDirection: direction,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Card(
              color: Theme.of(context).colorScheme.surface,
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.report_problem_outlined,
                      size: 48,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr('Un problème est survenu'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(message, style: const TextStyle(fontSize: 13)),
                    if (detail != null && detail!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        detail!,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (onRetry != null)
                      AccessibleButton(
                        label: tr('RÉESSAYER'),
                        icon: Icons.refresh,
                        tooltip: tr('Reconstruire cette section'),
                        onPressed: onRetry,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Error boundary de l'onglet Outils. Les erreurs de build d'un descendant
/// ne peuvent pas être interceptées par un `try/catch` classique : Flutter
/// les route vers `FlutterError.onError`, puis vers `ErrorWidget.builder`.
/// Ce boundary conserve le handler précédent (journalisation intacte) et
/// affiche une vue lisible avec reconstruction manuelle.
class AppErrorBoundary extends StatefulWidget {
  const AppErrorBoundary({
    super.key,
    required this.child,
    this.label = 'Outils',
  });

  final Widget child;
  final String label;

  @override
  State<AppErrorBoundary> createState() => _AppErrorBoundaryState();
}

class _AppErrorBoundaryState extends State<AppErrorBoundary> {
  FlutterErrorDetails? _details;
  FlutterExceptionHandler? _previousHandler;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _previousHandler = FlutterError.onError;
    FlutterError.onError = _onError;
  }

  @override
  void dispose() {
    if (identical(FlutterError.onError, _onError)) {
      FlutterError.onError = _previousHandler;
    }
    super.dispose();
  }

  void _onError(FlutterErrorDetails details) {
    // Journalisation honnête : le handler d'origine reste appelé.
    final previous = _previousHandler;
    if (previous != null) {
      previous(details);
    } else {
      FlutterError.dumpErrorToConsole(details);
    }
    // L'erreur survient pendant un build : on diffère la reconstruction.
    scheduleMicrotask(() {
      if (!mounted) return;
      setState(() => _details = details);
    });
  }

  void _retry() {
    setState(() {
      _details = null;
      _generation++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    if (details == null) {
      return KeyedSubtree(
        key: ValueKey<int>(_generation),
        child: widget.child,
      );
    }
    return ErrorFallbackView(
      message: 'La section ${widget.label} a rencontré une erreur. '
          'Aucune modification n’a été appliquée automatiquement.',
      detail: details.exceptionAsString(),
      onRetry: _retry,
    );
  }
}
