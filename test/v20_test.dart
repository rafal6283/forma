import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:forma/core/models.dart';
import 'package:forma/core/progress.dart';
import 'package:forma/core/rep_counter.dart';
import 'package:forma/core/rhythm_watch.dart';

void main() {
  test('czujka rytmu: zatokowy w wysiłku regularny, migotanie nieregularne', () {
    final rnd = math.Random(3);
    final sinus = [for (var i = 0; i < 32; i++) 420 + rnd.nextDouble() * 12];
    expect(RhythmWatch.irregular(sinus), isFalse);
    final af = [for (var i = 0; i < 32; i++) 300 + rnd.nextDouble() * 350];
    expect(RhythmWatch.irregular(af), isTrue);
    // pojedyncze zgubione uderzenia paska to nie niemiarowość
    final dropped = [for (var i = 0; i < 32; i++) i % 10 == 5 ? 860.0 : 430.0];
    expect(RhythmWatch.irregular(dropped), isFalse);

    final w = RhythmWatch();
    String? why;
    for (var i = 0; i < 64; i++) {
      why ??= w.addRr(af[i % 32]);
    }
    expect(why, isNotNull);
    final w2 = RhythmWatch();
    String? hi;
    for (var i = 0; i < 40; i++) {
      hi ??= w2.addBpm(200, 180);
    }
    expect(hi, contains('200'));
  });

  test('technika: opadające biodra w pompce', () {
    final f = FormCheck(const RepModel(Track.elbow, 170, 80));
    final pts = {
      'shoulderL': const P3(100, 200), 'hipL': const P3(250, 260), 'ankleL': const P3(400, 200),
    };
    f.frame(pts, 0.8);
    expect(f.rep(0), FormCheck.sag);
    f.frame(pts, 0.8);
    expect(f.rep(500), FormCheck.sag); // też za szybko, ale biodra ważniejsze
    expect(f.faults[FormCheck.fast], 1);
    expect(f.summary, contains('biodra opadały 2×'));
  });

  test('postęp siłowy – szacowane maksimum', () {
    Session s(int day, double kg, int reps) => Session.fromJson({
          'id': 's$day',
          'start': DateTime(2026, 11, day, 18).toIso8601String(),
          'end': DateTime(2026, 11, day, 18, 40).toIso8601String(),
          'done': [
            {'ex': 'db_row', 's': 40, 'r': reps, 'w': kg},
          ],
        });
    final p = strengthProgress([s(1, 10, 10), s(5, 12, 10)]);
    expect(p.keys, ['db_row']);
    expect(p['db_row']!.last.$2, closeTo(16, 0.01));
  });
}
