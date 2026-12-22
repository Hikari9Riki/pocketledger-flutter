import 'dart:math';
import 'dart:typed_data';
import 'package:onnxruntime/onnxruntime.dart';
import '../data/rules.dart';
import 'audit.dart';
import 'features.dart';
import 'layout.dart';
import 'patterns.dart';

typedef Prediction = ({List<List<double>> roles, List<double> totals});
Float32List standardize(
  List<Float32List> matrix,
  Json calibration,
  String prefix,
  int size,
) {
  if (matrix.isEmpty) return Float32List(size);
  Float32List values(String suffix) => Float32List.fromList(
    (calibration['${prefix}_scaler_$suffix'] as List)
        .map((e) => (e as num).toDouble())
        .toList(),
  );
  final mean = values('mean'), scale = values('scale');
  final out = Float32List(matrix.length * size);
  for (final (i, row) in matrix.indexed) {
    if (row.length != size) throw StateError('Unexpected feature dimension');
    for (var j = 0; j < size; j++) {
      out[i * size + j] = row[j] - mean[j];
      if (scale[j] != 0) out[i * size + j] /= scale[j];
    }
  }
  return out;
}

class Hybrid {
  final Json calibration;
  final _options = OrtSessionOptions()
    ..setInterOpNumThreads(1)
    ..setIntraOpNumThreads(1);
  late final OrtSession session;
  Hybrid(Uint8List bytes, this.calibration) {
    session = OrtSession.fromBuffer(bytes, _options);
  }
  void close() {
    session.release();
    _options.release();
    OrtEnv.instance.release();
  }

  Prediction predict(Features features) {
    final opts = OrtRunOptions();
    final inputs = <String, OrtValue>{};
    List<OrtValue?> outputs = [];
    try {
      inputs['row_features'] = OrtValueTensor.createTensorWithDataList(
        standardize(features.rowVectors, calibration, 'row', 96),
        [features.rows.length, 96],
      );
      inputs['cand_features'] = OrtValueTensor.createTensorWithDataList(
        standardize(features.moneyVectors, calibration, 'cand', 48),
        [max(1, features.candidates.length), 48],
      );
      outputs = session.run(opts, inputs);
      final rt = max(.05, calibration['row_temperature'] as num),
          ct = max(.05, calibration['cand_temperature'] as num);
      final roles = <List<double>>[];
      for (final row in outputs.first!.value as List) {
        final logits = (row as List).cast<double>(), peak = logits.reduce(max);
        final weights = logits
            .map((x) => exp(((x - peak) / rt).clamp(-40, 40)))
            .toList();
        final sum = weights.reduce((a, b) => a + b);
        roles.add(weights.map((w) => w / sum).toList());
      }
      final totals = <double>[];
      for (final v in outputs.last!.value as List) {
        final double x = v is List ? v.first : v;
        totals.add(1 / (1 + exp(-(x / ct).clamp(-40, 40))));
      }
      return (roles: roles, totals: totals);
    } finally {
      for (final v in [...outputs, ...inputs.values]) {
        v?.release();
      }
      opts.release();
    }
  }

  Json extract(
    Rows rows,
    Rows boxes, {
    double blur = 100,
    bool warped = false,
    int pages = 1,
  }) {
    final scores = boxes
        .map((b) => (b['confidence'] as num).toDouble())
        .toList();
    double rounded(double p) => double.parse(p.toStringAsFixed(4));
    final draft = <String, dynamic>{
      ...parseRows(rows),
      'schema_version': 1,
      'status': 'draft',
      'currency': 'MYR',
      'page_count': pages,
      'total_only_confirmed': false,
      'discrepancy_reason': null,
      'blur_score': double.parse(blur.toStringAsFixed(2)),
      'dewarped': warped,
      'raw_rows': rows.map((r) => r['text']).toList(),
      'ocr_stats': {
        'box_count': scores.length,
        'mean_confidence': scores.isEmpty
            ? 0
            : rounded(scores.reduce((a, b) => a + b) / scores.length),
        'min_confidence': scores.isEmpty ? 0 : rounded(scores.reduce(min)),
      },
    };
    final Json h = draft['header'], s = draft['summary'];
    final conf = <String, double>{
      'company_name': h['company_name'] == null ? 0 : .65,
      'date': h['date'] == null ? 0 : .70,
      'address': h['address'] == null ? 0 : .60,
      'total_sen': s['total_sen'] == null ? 0 : .72,
    };
    final meta = <String, dynamic>{
      'onnx_applied': false,
      'field_confidences': conf,
    };
    draft['extractor_meta'] = meta;
    final base = audit(draft);
    draft['audit'] = base;
    if (rows.isEmpty) return draft;
    final features = Features(rows, s, base['items_sum_sen']);
    final result = predict(features);
    meta.addAll({
      'onnx_applied': true,
      'model_version': calibration['model_version'],
    });
    final roles = result.roles;
    final text = features.text;
    bool eligible(int i) =>
        alpha(text(i)) >= 3 && !reHeaderNoise.hasMatch(text(i));
    final companies = List.generate(
      min(8, rows.length),
      (i) => i,
    ).where(eligible).toList();
    if (companies.isNotEmpty) {
      final best = companies.reduce(
            (a, b) => roles[a][1] >= roles[b][1] ? a : b,
          ),
          p = roles[best][1];
      if (p >= .30) {
        var start = best, end = best;
        while (start > 0 && roles[start - 1][1] >= .32 && eligible(start - 1)) {
          start--;
        }
        while (end + 1 < min(8, rows.length) &&
            eligible(end + 1) &&
            (roles[end + 1][1] >= .35 ||
                end == best && reCompanySuffix.hasMatch(text(end + 1)))) {
          end++;
        }
        String part(int i) => clean(text(i).replaceAll(reSsm, ''))
            .replaceFirst(
              rx(r'^(?:WELCOME\s+TO|TAX\s+INVOICE)\s*[:\-]*\s*'),
              '',
            )
            .replaceAll(RegExp(r'^[ ,.;:(-]+|[ ,.;:(-]+$'), '');
        final name = canonical(
              [for (var i = start; i <= end; i++) part(i)].join(' '),
            ),
            rule = canonical(h['company_name']);
        final bare = rx(
          r'^(?:SDN\s*BHD|BHD|BERHAD|ENTERPRISE|TRADING|PLT|MALAYSIA|\(M\)|&.*)$',
        ).hasMatch(name);
        final tail =
            name.length + 3 < rule.length &&
            rule.endsWith(name) &&
            !reHeaderNoise.hasMatch(rule);
        if (name.length >= 3 && !bare && !tail) {
          if (rule.isEmpty || p >= .55 || reHeaderNoise.hasMatch(rule)) {
            h['company_name'] = name;
          }
          conf['company_name'] = rounded(p);
        }
      }
    }
    final addresses = <String>[];
    double sum = 0, bestDate = -1;
    String? day;
    for (var i = 0; i < rows.length; i++) {
      final t = text(i).trim(), d = malaysianDate(t);
      if (d != null && roles[i][3] > bestDate) {
        day = d;
        bestDate = roles[i][3];
      }
      if (i >= 14 ||
          companies.isNotEmpty && i == companies.first && roles[i][1] >= .55) {
        continue;
      }
      if (roles[i][2] >= .45 &&
          !reHeaderNoise.hasMatch(t) &&
          d == null &&
          canonical(t) != canonical(h['company_name'])) {
        addresses.add(t);
        sum += roles[i][2];
      }
    }
    if (addresses.isNotEmpty) {
      h['address'] = addresses.join(', ');
      conf['address'] = rounded(sum / addresses.length);
    }
    if (day != null) {
      if (h['date'] == null || bestDate >= .40) h['date'] = day;
      conf['date'] = rounded(bestDate);
    }
    if (features.candidates.isNotEmpty) {
      final p = result.totals.reduce(max);
      final value = features.candidates[result.totals.indexOf(p)].value;
      var source = 'rule_fallback_low_conf';
      if (s['total_sen'] == null && p >= .25) {
        s['total_sen'] = value;
        source = 'onnx_recovered';
      } else if (p >= calibration['cand_threshold']) {
        if (s['total_sen'] == value) {
          source = 'agreed';
        } else if (p >= .65 || !base['math_passed']) {
          s['total_sen'] = value;
          source = 'onnx_override';
        } else {
          source = 'rule_kept_tie';
        }
      }
      meta['total_source'] = source;
      conf['total_sen'] = rounded(p);
    }
    final evidence = <String, dynamic>{};
    void attach(String field, String key, Json? box) {
      if (box != null) evidence[field] = {...box, 'confidence': conf[key]};
    }

    final merchant = normalized(h['company_name']);
    if (merchant.isNotEmpty) {
      attach(
        'merchant_name',
        'company_name',
        boxes
            .where(
              (b) => normalized(b['text']).contains(
                merchant.substring(0, min(merchant.length, 10)).trim(),
              ),
            )
            .firstOrNull,
      );
    }
    if (h['date'] != null) {
      attach(
        'transaction_date',
        'date',
        boxes.where((b) => malaysianDate(b['text']) == h['date']).firstOrNull,
      );
    }
    if (s['total_sen'] != null) {
      attach(
        'total_sen',
        'total_sen',
        boxes.reversed
            .where(
              (b) => b['text']
                  .replaceAll(',', '.')
                  .contains(amount(s['total_sen'])),
            )
            .firstOrNull,
      );
    }
    draft['field_evidence'] = evidence;
    final checked = audit(draft);
    final Json warnings = checked['field_warnings'];
    if (s['total_sen'] != null && conf['total_sen']! < .8) {
      warnings['total_rm'] ??= 'Check this amount against your receipt.';
    }
    if (h['date'] != null && conf['date']! < .8) {
      warnings['transaction_date'] ??= 'Confirm purchase date.';
    }
    if (h['company_name'] != null && conf['company_name']! < .65) {
      warnings['merchant_name'] ??= 'Check store name.';
    }
    if (conf['total_sen']! < .8 || conf['date']! < .8) {
      checked['low_confidence_flag'] = 1;
    }
    draft['audit'] = checked;
    return draft;
  }
}

bool betterPass(Json a, Json b) {
  List<num> score(Json d) {
    final Json c = d['extractor_meta']['field_confidences'];
    return [
      d['audit']['math_passed'] ? 1 : 0,
      [
        d['summary']['total_sen'],
        d['header']['date'],
        d['header']['company_name'],
      ].where((e) => e != null).length,
      ((c['date'] + c['total_sen']) * 1000).round(),
      d['items'].length,
    ];
  }

  final first = score(a), second = score(b);
  for (var i = 0; i < 4; i++) {
    if (first[i] != second[i]) return first[i] > second[i];
  }
  return false;
}
