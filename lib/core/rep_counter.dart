import 'dart:math' as math;

import 'figure.dart';
import 'models.dart';

/// Punkt ciała z kamery (współrzędne obrazu; z — głębia szacowana przez model).
class P3 {
  final double x, y, z;
  final double conf;
  const P3(this.x, this.y, [this.z = 0, this.conf = 1]);
}

/// Kąt w stawie b (stopnie, 0–180) między odcinkami b→a i b→c.
double angle3(P3 a, P3 b, P3 c) {
  final ux = a.x - b.x, uy = a.y - b.y, uz = a.z - b.z;
  final vx = c.x - b.x, vy = c.y - b.y, vz = c.z - b.z;
  final nu = math.sqrt(ux * ux + uy * uy + uz * uz), nv = math.sqrt(vx * vx + vy * vy + vz * vz);
  if (nu == 0 || nv == 0) return 180;
  final cos = ((ux * vx + uy * vy + uz * vz) / (nu * nv)).clamp(-1.0, 1.0);
  return math.acos(cos) * 180 / math.pi;
}

/// Śledzony staw: [a, b, c] — kąt w b. Nazwy jak w postaci animacji (bez strony).
enum Track { knee, hip, elbow, shoulder }

const trackLabel = {Track.knee: 'kolano', Track.hip: 'biodro', Track.elbow: 'łokieć', Track.shoulder: 'bark'};

/// Punkty postaci tworzące kąt (środkowy = staw).
const _figJoints = {
  Track.knee: ('hp', 'kn', 'an'),
  Track.hip: ('sh', 'hp', 'kn'),
  Track.elbow: ('sh', 'el', 'ha'),
  Track.shoulder: ('hp', 'sh', 'el'),
};

/// Kąt stawu w pozie animacji (strona N lub F).
double figAngle(Joints j, Track t, String side) {
  final (a, b, c) = _figJoints[t]!;
  P3 p(String k) {
    final o = j['$k$side'];
    return P3(o.dx, o.dy);
  }

  return angle3(p(a), p(b), p(c));
}

/// Wzorzec ruchu z animacji: który staw, kąt startowy, kąt skrajny.
class RepModel {
  final Track track;
  final double start, far;
  const RepModel(this.track, this.start, this.far);

  double get range => (far - start).abs();

  /// Postęp 0 (start) … 1 (pełny zakres) dla kąta.
  double progress(double a) => (a - start) / (far - start);

  /// Z animacji ćwiczenia: staw z największym zakresem ruchu. Null — ćwiczenie statyczne (liczymy czas).
  static RepModel? of(Exercise e) {
    final keys = e.anim.keys;
    if (keys.length < 2 || e.isStatic) return null;
    RepModel? best;
    for (final t in Track.values) {
      for (final side in const ['N', 'F']) {
        final angs = [for (final k in keys) figAngle(Joints.of(k), t, side)];
        final st = angs.first;
        var far = st;
        for (final a in angs) {
          if ((a - st).abs() > (far - st).abs()) far = a;
        }
        final m = RepModel(t, st, far);
        // przy zbliżonym zakresie wolimy staw dolny (stabilniej widoczny)
        if (best == null || m.range > best.range + 5) best = m;
      }
    }
    if (best == null || best.range < 25) return null;
    return best;
  }
}

/// Licznik powtórzeń z kąta stawu: start → zakres → powrót = 1 powtórzenie; ocena zakresu ruchu.
class RepCounter {
  final RepModel model;
  RepCounter(this.model);

  int reps = 0;
  final List<double> roms = []; // zakres każdego powtórzenia (1 = pełny jak w animacji)
  final Map<String, List<double>> sideRoms = {'L': [], 'R': []}; // zakres wg strony ciała (jednostronne)
  String? _side, _peakSide;
  double? _smooth;
  bool _down = false;
  double _peak = 0;
  double _lastRepAt = -1e9;
  double current = 0; // bieżący postęp 0..1+

  static const enter = 0.55, leave = 0.3;

  /// Nowy pomiar kąta w chwili [ms]. Zwraca true, gdy właśnie zaliczono powtórzenie.
  bool add(double angle, double ms, {String? side}) {
    _side = side;
    _smooth = _smooth == null ? angle : _smooth! * 0.5 + angle * 0.5;
    final p = model.progress(_smooth!);
    current = p;
    if (!_down) {
      if (p >= enter) {
        _down = true;
        _peak = p;
        _peakSide = _side;
      }
      return false;
    }
    if (p > _peak) {
      _peak = p;
      _peakSide = _side;
    }
    if (p <= leave && ms - _lastRepAt > 400) {
      _down = false;
      reps++;
      roms.add(_peak.clamp(0.0, 1.3).toDouble());
      if (_peakSide != null) sideRoms[_peakSide]!.add(_peak.clamp(0.0, 1.3).toDouble());
      _lastRepAt = ms;
      return true;
    }
    return false;
  }

  double? get lastRom => roms.isEmpty ? null : roms.last;
  double? get avgRom => roms.isEmpty ? null : roms.reduce((a, b) => a + b) / roms.length;

  /// Różnica stron (ćwiczenia jednostronne): (lewa %, prawa %) — gdy obie mają co najmniej 2 powtórzenia.
  (int, int)? get asymmetry {
    final l = sideRoms['L']!, r = sideRoms['R']!;
    if (l.length < 2 || r.length < 2) return null;
    int avg(List<double> v) => (math.min(1.0, v.reduce((a, b) => a + b) / v.length) * 100).round();
    return (avg(l), avg(r));
  }

  /// Ocena zakresu w punktach 0–100.
  int? get score => avgRom == null ? null : (math.min(1.0, avgRom!) * 100).round();

  /// Krótka podpowiedź po powtórzeniu.
  String? get cue {
    final r = lastRom;
    if (r == null) return null;
    if (r >= 0.9) return 'Pełny zakres';
    final deeper = model.far < model.start; // zginanie stawu
    return switch (model.track) {
      Track.knee || Track.hip => deeper ? 'Zejdź niżej' : 'Wyprostuj mocniej',
      Track.elbow => deeper ? 'Zegnij łokcie bardziej' : 'Wyprostuj ręce do końca',
      Track.shoulder => 'Większy zakres w barkach',
    };
  }
}

/// Kąt stawu z punktów kamery — strona, która jest dalej w ruchu (działa też dla ćwiczeń jednostronnych).
/// [pts] — klucze: shoulderL/R, elbowL/R, wristL/R, hipL/R, kneeL/R, ankleL/R.
double? cameraAngle(Map<String, P3> pts, RepModel m) => cameraAngleSide(pts, m)?.$1;

/// Jak [cameraAngle], z informacją, która strona ciała ('L'/'R') była dalej w ruchu.
(double, String)? cameraAngleSide(Map<String, P3> pts, RepModel m) {
  double? side(String s) {
    P3? g(String k) => pts['$k$s'];
    final (a, b, c) = switch (m.track) {
      Track.knee => (g('hip'), g('knee'), g('ankle')),
      Track.hip => (g('shoulder'), g('hip'), g('knee')),
      Track.elbow => (g('shoulder'), g('elbow'), g('wrist')),
      Track.shoulder => (g('hip'), g('shoulder'), g('elbow')),
    };
    if (a == null || b == null || c == null) return null;
    if (math.min(a.conf, math.min(b.conf, c.conf)) < 0.5) return null;
    return angle3(a, b, c);
  }

  final l = side('L'), r = side('R');
  if (l == null) return r == null ? null : (r, 'R');
  if (r == null) return (l, 'L');
  return m.progress(l) >= m.progress(r) ? (l, 'L') : (r, 'R');
}

/// Ocena techniki z kamery w trakcie powtórzeń: typowe błędy, które widać z punktów ciała.
/// – pompki i podobne (ciało poziomo, ruch w łokciach): opadające albo zadarte biodra,
/// – przysiady i wykroki (ciało pionowo, ruch w kolanach): mocne pochylenie tułowia, kolana do środka (przodem),
/// – wszystkie: za szybkie powtórzenia.
class FormCheck {
  final RepModel model;
  FormCheck(this.model);

  /// Błąd → w ilu powtórzeniach wystąpił.
  final Map<String, int> faults = {};
  final Set<String> _rep = {};
  double? _lastRepMs;

  static const sag = 'Biodra wyżej – ciało w linii';
  static const pike = 'Biodra niżej – ciało w linii';
  static const lean = 'Klatka wyżej, plecy proste';
  static const valgus = 'Kolana na zewnątrz';
  static const fast = 'Wolniej, kontroluj ruch';

  static P3? _mid(Map<String, P3> p, String k) {
    final l = p['${k}L'], r = p['${k}R'];
    final ok = [l, r].whereType<P3>().where((x) => x.conf >= 0.5).toList();
    if (ok.isEmpty) return null;
    if (ok.length == 1) return ok.first;
    return P3((ok[0].x + ok[1].x) / 2, (ok[0].y + ok[1].y) / 2, 0, math.min(ok[0].conf, ok[1].conf));
  }

  /// Kadr: [progress] – bieżący postęp powtórzenia (0 start … 1 pełny zakres).
  void frame(Map<String, P3> pts, double progress) {
    final sh = _mid(pts, 'shoulder'), hp = _mid(pts, 'hip');
    final an = _mid(pts, 'ankle') ?? _mid(pts, 'knee');
    if (sh == null || hp == null || an == null) return;
    final horizontal = (an.x - sh.x).abs() > (an.y - sh.y).abs() * 1.5;
    if (horizontal && model.track == Track.elbow) {
      final a = angle3(sh, hp, an);
      if (a < 160) {
        // położenie bioder względem linii bark–kostka (y obrazu rośnie w dół)
        final t = ((hp.x - sh.x) / (an.x - sh.x)).clamp(0.0, 1.0);
        final lineY = sh.y + (an.y - sh.y) * t;
        _rep.add(hp.y > lineY ? sag : pike);
      }
    }
    if (!horizontal && model.track == Track.knee && progress > 0.7) {
      final dx = (sh.x - hp.x).abs(), dy = (sh.y - hp.y).abs();
      if (dy > 0 && math.atan(dx / dy) * 180 / math.pi > 50) _rep.add(lean);
      final kL = pts['kneeL'], kR = pts['kneeR'], aL = pts['ankleL'], aR = pts['ankleR'];
      final hL = pts['hipL'], hR = pts['hipR'];
      if (kL != null && kR != null && aL != null && aR != null && hL != null && hR != null &&
          [kL, kR, aL, aR].every((p) => p.conf >= 0.6)) {
        final hipW = (hL.x - hR.x).abs(), ankW = (aL.x - aR.x).abs(), kneeW = (kL.x - kR.x).abs();
        // przodem do kamery (biodra wyraźnie szerokie) i kolana węziej niż stopy
        if (hipW > (sh.y - hp.y).abs() * 0.3 && ankW > 0 && kneeW < ankW * 0.75) _rep.add(valgus);
      }
    }
  }

  /// Koniec powtórzenia w chwili [ms]: zwraca podpowiedź (najważniejszy błąd) albo null.
  String? rep(double ms) {
    if (_lastRepMs != null && ms - _lastRepMs! < 900) _rep.add(fast);
    _lastRepMs = ms;
    for (final f in _rep) {
      faults[f] = (faults[f] ?? 0) + 1;
    }
    final first = [sag, pike, lean, valgus, fast].where(_rep.contains).firstOrNull;
    _rep.clear();
    return first;
  }

  /// Podsumowanie po serii, np. „biodra opadały 3×”.
  String? get summary {
    if (faults.isEmpty) return null;
    String name(String f) => switch (f) {
          sag => 'biodra opadały',
          pike => 'biodra za wysoko',
          lean => 'tułów za mocno pochylony',
          valgus => 'kolana do środka',
          _ => 'za szybko',
        };
    return faults.entries.map((e) => '${name(e.key)} ${e.value}×').join(', ');
  }
}
