import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gativani_app/services/tts/indic_tiny/telugu_normalizer.dart';

/// Expected strings are hand-derived from the model's number tables (numbers.py, lang "te") and the extensions' own rules.
/// All Telugu sentences here are neutral test text written for this file (no newspaper content).
/// Intentional differences from the model's own normaliser (measured with the owner's reference dump of 2026-11-13, 5 of ~1,140
/// compared cases). Value = what this port reads.
/// - "12/13", "3/4", "1:2": the model leaves the digits (its tokenizer then drops them, so nothing is spoken); this port reads them.
/// - "5వ", "12వ …": the model glues "వ" to the cardinal ("ఐదువ"); this port reads the Telugu ordinal ("ఐదవ", "పన్నెండవ").
const _knownDifferences = {
  '12/13': 'పన్నెండు/పదమూడు',
  '3/4': 'మూడు/నాలుగు',
  '1:2': 'ఒకటి:రెండు',
  '5వ': 'ఐదవ',
  '12వ తేదీ': 'పన్నెండవ తేదీ',
};

void main() {
  const n = TeluguNormalizer();

  group('cardinals (model port)', () {
    test('0..99', () {
      expect(TeluguNormalizer.cardinal(0), 'సున్నా');
      expect(TeluguNormalizer.cardinal(15), 'పదిహేను');
      expect(TeluguNormalizer.cardinal(21), 'ఇరవై ఒకటి');
      expect(TeluguNormalizer.cardinal(99), 'తొంభై తొమ్మిది');
    });
    test('hundreds, final and non-final forms', () {
      expect(TeluguNormalizer.cardinal(100), 'వంద');
      expect(TeluguNormalizer.cardinal(140), 'నూట నలభై');
      expect(TeluguNormalizer.cardinal(300), 'మూడు వందలు');
      expect(TeluguNormalizer.cardinal(305), 'మూడు వందల ఐదు');
    });
    test('thousand, lakh, crore', () {
      expect(TeluguNormalizer.cardinal(1000), 'వెయ్యి');
      expect(TeluguNormalizer.cardinal(2026), 'రెండు వేల ఇరవై ఆరు');
      expect(TeluguNormalizer.cardinal(10000), 'పది వేలు');
      expect(TeluguNormalizer.cardinal(100000), 'ఒక లక్ష');
      expect(TeluguNormalizer.cardinal(130650), 'ఒక లక్ష ముప్పై వేల ఆరు వందల యాభై');
      expect(TeluguNormalizer.cardinal(10000000), 'ఒక కోటి');
      expect(TeluguNormalizer.cardinal(25000000), 'రెండు కోట్ల యాభై లక్షలు'); // 2 crore 50 lakh
      expect(TeluguNormalizer.cardinal(250000000), 'ఇరవై ఐదు కోట్లు');
    });
    test('out of range throws', () {
      expect(() => TeluguNormalizer.cardinal(1000000000), throwsRangeError);
      expect(() => TeluguNormalizer.cardinal(-1), throwsRangeError);
    });
    test('no cardinal is empty or has double spaces', () {
      for (var i = 0; i < 20000; i++) {
        final w = TeluguNormalizer.cardinal(i);
        expect(w.isNotEmpty && !w.contains('  ') && w == w.trim(), true, reason: '$i -> "$w"');
      }
    });
  });

  group('digits in text (model port)', () {
    test('joins to Telugu letters, grouping, leading zeros', () {
      expect(n.normalize('140ఏళ్ల'), 'నూట నలభైఏళ్ల');
      expect(n.normalize('ఇది 140 ఏళ్ల చరిత్ర'), 'ఇది నూట నలభై ఏళ్ల చరిత్ర');
      expect(n.normalize('1,30,650'), TeluguNormalizer.cardinal(130650));
      expect(n.normalize('1,234'), TeluguNormalizer.cardinal(1234));
      expect(n.normalize('007'), 'సున్నా సున్నా ఏడు');
      expect(n.normalize('1234567890'), 'ఒకటి రెండు మూడు నాలుగు ఐదు ఆరు ఏడు ఎనిమిది తొమ్మిది సున్నా');
    });
    test('Telugu digits read like ASCII', () {
      expect(n.normalize('౧౫'), 'పదిహేను');
    });
  });

  group('cleaning (model port)', () {
    test('whitespace, zero-width, repeated vowel sign, composition', () {
      expect(n.normalize('ఎందరో  మహానుభావులు\n\tఅందరికీ'), 'ఎందరో మహానుభావులు అందరికీ');
      expect(n.normalize('కా​ల‍ం'), 'కాలం');
      expect(n.normalize('కిి'), 'కి');
      expect(n.normalize('వాడై'), 'వాడై');
    });
    test('non-speech tags and Latin glosses are dropped', () {
      expect(n.normalize('హలో [noise] ప్రపంచం'), 'హలో ప్రపంచం');
      expect(n.normalize('స్మార్ట్ఫోన్ (smart phone) వాడకం'), 'స్మార్ట్ఫోన్ వాడకం');
    });
  });

  group('extensions (AI proposals)', () {
    test('percent', () {
      expect(n.normalize('15%'), 'పదిహేను శాతం');
      expect(n.normalize('15 శాతం'), 'పదిహేను శాతం');
      expect(n.normalize('2.5%'), 'రెండు పాయింట్ ఐదు శాతం');
    });
    test('rupees', () {
      expect(n.normalize('₹500'), 'ఐదు వందలు రూపాయలు');
      expect(n.normalize('రూ. 10 వేలు'), 'పది వేల రూపాయలు');
      expect(n.normalize('₹1,30,650'), '${TeluguNormalizer.cardinal(130650)} రూపాయలు');
      expect(n.normalize('రూ.40 వేల కోట్లు'), 'నలభై వేల కోట్ల రూపాయలు');
      expect(n.normalize('రూ. 15 కోట్లు'), 'పదిహేను కోట్ల రూపాయలు');
      expect(n.normalize('రూ.1.5 లక్షలు'), 'ఒకటిన్నర లక్షల రూపాయలు');
      expect(n.normalize('₹2.5 కోట్లు'), 'రెండున్నర కోట్ల రూపాయలు');
    });
    test('dates', () {
      expect(n.normalize('12-11-2026'), 'నవంబరు పన్నెండవ తేదీ రెండు వేల ఇరవై ఆరు');
      expect(n.normalize('1/3/2025'), 'మార్చి మొదటి తేదీ రెండు వేల ఇరవై ఐదు');
      expect(n.normalize('31.12.1999'), 'డిసెంబరు ముప్పై ఒకటవ తేదీ వెయ్యి తొమ్మిది వందల తొంభై తొమ్మిది');
      // not a date: month 13
      expect(n.normalize('5-13-2026'), isNot(contains('డిసెంబరు')));
    });
    test('dates: "05.12.2026" = డిసెంబరు ఐదవ తేదీ రెండు వేల ఇరవై ఆరు, in every common written form', () {
      const want = 'డిసెంబరు ఐదవ తేదీ రెండు వేల ఇరవై ఆరు';
      for (final t in ['05.12.2026', '5.12.2026', '05-12-2026', '05/12/2026', '2026-12-05', '05.12.26']) {
        expect(n.normalize(t), want, reason: t);
      }
      expect(n.normalize('ఈ నెల 05.12.2026న ఎన్నికలు'), 'ఈ నెల డిసెంబరు ఐదు రెండు వేల ఇరవై ఆరున ఎన్నికలు', reason: 'with the suffix న the day is a plain number');
      expect(n.normalize('05.12.2026కు'), 'డిసెంబరు ఐదు రెండు వేల ఇరవై ఆరుకు');
      expect(n.normalize('15.08.1947'), 'ఆగస్టు పదిహేనవ తేదీ వెయ్యి తొమ్మిది వందల నలభై ఏడు');
    });
    test('a date next to the word తేదీ does not say తేదీ twice', () {
      expect(n.normalize('తేదీ 05-12-2026 నాడు'), 'తేదీ డిసెంబరు ఐదు రెండు వేల ఇరవై ఆరు నాడు');
      expect(n.normalize('05.12.2026 తేదీన'), 'డిసెంబరు ఐదు రెండు వేల ఇరవై ఆరు తేదీన');
      expect(n.normalize('12.11.2026 తేదీన'), 'నవంబరు పన్నెండు రెండు వేల ఇరవై ఆరు తేదీన');
    });
    test('things that are not dates stay as they were: month 13, three-part numbers, versions', () {
      expect(n.normalize('25.30.2026'), isNot(contains('తేదీ')));
      expect(n.normalize('5-13-2026'), isNot(contains('తేదీ')));
      expect(n.normalize('2026-13-05'), isNot(contains('తేదీ')));
    });
    test('times', () {
      expect(n.normalize('5:00'), 'ఐదు గంటలు');
      expect(n.normalize('10:30'), 'పదిన్నర');
      expect(n.normalize('10:45'), 'పది గంటల నలభై ఐదు నిమిషాలు');
      expect(n.normalize('10:30 గంటలకు'), 'పదిన్నర గంటలకు', reason: 'the word గంటలకు is not said twice');
    });
    test('a time written with a dot is a time, not "eleven point three zero"', () {
      expect(n.normalize('ఉదయం సుమారు 11.30 గంటల సమయంలో'), 'ఉదయం సుమారు పదకొండున్నర గంటల సమయంలో');
      expect(n.normalize('రాత్రి 8.15 గంటలకు'), 'రాత్రి ఎనిమిది గంటల పదిహేను నిమిషాలకు');
      expect(n.normalize('5.45 గంటలకు'), 'ఐదు గంటల నలభై ఐదు నిమిషాలకు');
      expect(n.normalize('ఉదయం 9.00 గంటలకు'), 'ఉదయం తొమ్మిది గంటలకు');
      expect(n.normalize('మధ్యాహ్నం 12.30 గంటలకు'), 'మధ్యాహ్నం పన్నెండున్నర గంటలకు');
      expect(n.normalize('ఉదయం 6.30కు'), 'ఉదయం ఆరున్నరకు', reason: 'a time-of-day word before it is enough');
      expect(n.normalize('సాయంత్రం 4.30 నుంచి 6.00 గంటల వరకు'), 'సాయంత్రం నాలుగున్నర నుంచి ఆరు గంటల వరకు');
      expect(n.normalize('10.30 గంటల నుంచి 12.15 గంటల వరకు'), 'పదిన్నర గంటల నుంచి పన్నెండు గంటల పదిహేను నిమిషాల వరకు');
      expect(n.normalize('1.30 గంటలకు'), 'ఒకటిన్నర గంటలకు');
      expect(n.normalize('8.30 గంటలకు'), 'ఎనిమిదిన్నర గంటలకు');
    });
    test('time ranges: both ends are times', () {
      expect(n.normalize('ఉదయం 10.30 నుంచి 11.00 వరకు'), 'ఉదయం పదిన్నర నుంచి పదకొండు గంటల వరకు');
      expect(n.normalize('4.15 - 5.30 గంటల మధ్య'), 'నాలుగు గంటల పదిహేను నిమిషాలు - ఐదున్నర గంటల మధ్య');
    });
    test('an amount followed directly by a case suffix: "రూపాయలను", not "రూపాయలును"', () {
      expect(n.normalize('రూ.79,900ను తిరిగి చెల్లించాలి'), 'డెబ్బై తొమ్మిది వేల తొమ్మిది వందలు రూపాయలను తిరిగి చెల్లించాలి');
      expect(n.normalize('రూ.500కు'), 'ఐదు వందలు రూపాయలకు');
    });
    test('"Rs." amounts are rupees too', () {
      expect(n.normalize('Rs.1,29,900'), 'ఒక లక్ష ఇరవై తొమ్మిది వేల తొమ్మిది వందలు రూపాయలు');
    });
    test('hundreds before a scale word take the joining form: "వెయ్యి రెండు వందల కోట్ల"', () {
      expect(n.normalize('రూ. 1,200 కోట్లు'), 'వెయ్యి రెండు వందల కోట్ల రూపాయలు');
      expect(n.normalize('300 కోట్లు'), 'మూడు వందల కోట్లు');
      expect(n.normalize('300 మంది'), 'మూడు వందలు మంది');
    });
    test('a phone number written as 5 + 5 digits is read digit by digit', () {
      expect(n.normalize('98765 43210'), 'తొమ్మిది ఎనిమిది ఏడు ఆరు ఐదు నాలుగు మూడు రెండు ఒకటి సున్నా');
    });
    test('a dotted number with no sign of a time stays a decimal', () {
      expect(n.normalize('ఉష్ణోగ్రత 10.30 డిగ్రీలు'), 'ఉష్ణోగ్రత పది పాయింట్ మూడు సున్నా డిగ్రీలు');
      expect(n.normalize('వృద్ధి 7.20 శాతం'), 'వృద్ధి ఏడు పాయింట్ రెండు సున్నా శాతం');
      expect(n.normalize('ధర 11.99'), 'ధర పదకొండు పాయింట్ తొమ్మిది తొమ్మిది');
      expect(n.normalize('25.30 గంటలకు'), isNot(contains('గంటల ముప్పై')), reason: 'hour 25 is not a time');
    });
    test('"2.5 లక్షల మంది" reads "రెండున్నర", other decimals stay "point"', () {
      expect(n.normalize('2.5 లక్షల మంది'), 'రెండున్నర లక్షల మంది');
      expect(n.normalize('3.5 శాతం'), 'మూడు పాయింట్ ఐదు శాతం');
      expect(n.normalize('2.75 లక్షల'), 'రెండు పాయింట్ ఏడు ఐదు లక్షల');
    });
    test('decimals', () {
      expect(n.normalize('3.5'), 'మూడు పాయింట్ ఐదు');
      expect(n.normalize('0.25'), 'సున్నా పాయింట్ రెండు ఐదు');
    });
    test('ordinals', () {
      expect(n.normalize('1వ'), 'మొదటి');
      expect(n.normalize('12వ తేదీ'), 'పన్నెండవ తేదీ');
      expect(n.normalize('20వ'), 'ఇరవయ్యవ');
    });
    test('units and acronyms', () {
      expect(n.normalize('5km'), 'ఐదు కిలోమీటర్లు');
      expect(n.normalize('10 kg'), 'పది కిలోలు');
      expect(n.normalize('BJP'), 'బి జె పి');
      expect(n.normalize('ISRO'), 'ఐ ఎస్ ఆర్ ఓ');
    });
    test('a full news-style sentence', () {
      expect(
        n.normalize('దేశ జనాభాలో 15% మంది, 12-11-2026న ₹500 చెల్లించారు.'),
        'దేశ జనాభాలో పదిహేను శాతం మంది, నవంబరు పన్నెండు రెండు వేల ఇరవై ఆరున ఐదు వందలు రూపాయలు చెల్లించారు.',
      );
    });
  });

  group('reference comparison (cases_te.json)', () {
    final cases = (jsonDecode(File('../../scripts/tts_reference/cases_te.json').readAsStringSync()) as Map)
        .map((k, v) => MapEntry(k as String, (v as List).cast<String>()));

    test('no ASCII digit survives in any case', () {
      final bad = <String>[];
      cases.forEach((g, list) {
        for (final c in list) {
          if (RegExp(r'[0-9]').hasMatch(n.normalize(c))) bad.add('$g: "$c" -> "${n.normalize(c)}"');
        }
      });
      expect(bad, isEmpty, reason: bad.take(20).join('\n'));
    });

    test('a comma directly between digits has no space after it (as the model does)', () {
      expect(n.normalize('1,2'), 'ఒకటి,రెండు');
      expect(n.normalize('12,34'), 'పన్నెండు,ముప్పై నాలుగు');
    });

    // Dump made by the owner with scripts/tts_reference/ref_numbers.py (model's Python); absent in CI, then nothing is compared.
    // Groups named ext_* are readings the model's normaliser does not have: not compared.
    test('every non-ext group equals the model\'s own normaliser when a reference dump is present', () {
      final f = File(Platform.environment['TTS_REF_JSON'] ?? '');
      if (f.path.isEmpty || !f.existsSync()) return;
      final ref = (jsonDecode(f.readAsStringSync()) as Map).map((k, v) => MapEntry(k as String, (v as Map).cast<String, String>()));
      final diffs = <String>[];
      ref.forEach((g, m) {
        if (g.startsWith('ext_')) return;
        m.forEach((k, v) {
          final got = n.normalize(k);
          if (_knownDifferences.containsKey(k)) {
            expect(got, _knownDifferences[k], reason: 'known difference for $k changed');
            expect(v, isNot(got), reason: '$k no longer differs from the model: remove it from _knownDifferences');
            return;
          }
          if (got != v) diffs.add('[$g] ${jsonEncode(k)}: model=${jsonEncode(v)} ours=${jsonEncode(got)}');
        });
      });
      expect(diffs, isEmpty, reason: '${diffs.length} differences:\n${diffs.take(60).join('\n')}');
    });
  });
}
