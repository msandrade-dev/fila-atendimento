import 'dart:async';

import 'package:flutter/widgets.dart';

/// Executa [onTick] a cada [interval] enquanto o aplicativo está visível.
///
/// Com o aplicativo em segundo plano (ou a aba do navegador oculta), as
/// consultas são suspensas; ao voltar, [onTick] é executado imediatamente e o
/// ciclo recomeça. Uma nova execução não começa enquanto a anterior não
/// terminar.
class PeriodicRefresh {
  PeriodicRefresh({
    required this.interval,
    required this.onTick,
  });

  final Duration interval;
  final Future<void> Function() onTick;

  Timer? _timer;
  AppLifecycleListener? _lifecycleListener;
  bool _running = false;
  bool _disposed = false;

  void start() {
    if (_disposed || _lifecycleListener != null) {
      return;
    }
    _lifecycleListener = AppLifecycleListener(
      onShow: () {
        _tick();
        _startTimer();
      },
      onHide: _stopTimer,
    );
    _startTimer();
  }

  void _startTimer() {
    _stopTimer();
    if (_disposed) {
      return;
    }
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _tick() async {
    if (_running || _disposed) {
      return;
    }
    _running = true;
    try {
      await onTick();
    } catch (_) {
      // Os controllers exibem os próprios erros; a atualização automática
      // apenas tenta de novo no próximo ciclo.
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _stopTimer();
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
  }
}
