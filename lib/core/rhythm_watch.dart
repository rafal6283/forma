import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

/// Czujka rytmu w czasie treningu (z odstępów RR opaski): bardzo nieregularny rytm przez ~1 min
/// (2 kolejne okna po 32 RR) albo tętno wyraźnie ponad maksimum przez 30 s. To NIE jest diagnoza –
/// tylko sygnał, żeby przerwać, odpocząć i zrobić EKG (np. w Polar EKG).
class RhythmWatch {
  static const window = 32;
  final List<double> _rr = [];
  int _irregularWindows = 0;
  int _overSec = 0;
  bool _fired = false;

  /// Okno RR (ms) nieregularne jak w migotaniu: po odrzuceniu artefaktów ≥ 50% kolejnych różnic > 12%
  /// i znormalizowane RMSSD > 0,1.
  static bool irregular(List<double> rr) {
    final ok = rr.where((v) => v >= 250 && v <= 2500).toList();
    if (ok.length < window * 0.8) return false;
    final sorted = [...ok]..sort();
    final med = sorted[sorted.length ~/ 2];
    // pojedyncze zgubione/podwójne uderzenia (artefakt paska) nie są niemiarowością
    final clean = ok.where((v) => v > med * 0.6 && v < med * 1.6).toList();
    if (clean.length < window * 0.75) return false;
    var big = 0;
    var sq = 0.0;
    for (var i = 1; i < clean.length; i++) {
      final d = clean[i] - clean[i - 1];
      if (d.abs() / clean[i - 1] > 0.12) big++;
      sq += d * d;
    }
    final mean = clean.reduce((a, b) => a + b) / clean.length;
    final nrmssd = math.sqrt(sq / (clean.length - 1)) / mean;
    return big / (clean.length - 1) >= 0.5 && nrmssd > 0.1;
  }

  /// Nowy odstęp RR (ms). Zwraca powód alarmu (raz na trening) albo null.
  String? addRr(double ms) {
    _rr.add(ms);
    if (_rr.length < window) return null;
    final w = List<double>.of(_rr);
    _rr.clear();
    _irregularWindows = irregular(w) ? _irregularWindows + 1 : 0;
    if (_irregularWindows >= 2 && !_fired) {
      _fired = true;
      return 'Bardzo nieregularny rytm serca od około minuty';
    }
    return null;
  }

  /// Co sekundę: tętno [bpm] wobec maksymalnego [maxHr].
  String? addBpm(int bpm, int maxHr) {
    _overSec = bpm > maxHr + 8 ? _overSec + 1 : 0;
    if (_overSec >= 30 && !_fired) {
      _fired = true;
      return 'Tętno $bpm – wyraźnie powyżej Twojego maksimum ($maxHr) od 30 s';
    }
    return null;
  }

  // ---- zapis sygnałów (dla Polar EKG i Doby przez Koofr) ----
  static const _key = 'rhythmAlerts';

  static Future<void> save(DateTime at, String reason) async {
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList(_key) ?? [];
    list.add(jsonEncode({'t': at.millisecondsSinceEpoch, 'r': reason}));
    await p.setStringList(_key, list.length > 200 ? list.sublist(list.length - 200) : list);
  }

  /// Plik „wymiana-zdarzen” (źródło forma-rytm): zdarzenia „af” = ostrzeżenia z treningów.
  static Future<List<int>> exchange() async {
    final p = await SharedPreferences.getInstance();
    final ev = [
      for (final s in p.getStringList(_key) ?? const <String>[])
        () {
          final j = jsonDecode(s) as Map<String, dynamic>;
          return {'type': 'af', 'start': j['t'], 'note': j['r']};
        }(),
    ];
    return utf8.encode(jsonEncode({
      'format': 'wymiana-zdarzen',
      'version': 1,
      'source': 'forma-rytm',
      'exported_at': DateTime.now().millisecondsSinceEpoch,
      'windows': const [],
      'events': ev,
    }));
  }
}
