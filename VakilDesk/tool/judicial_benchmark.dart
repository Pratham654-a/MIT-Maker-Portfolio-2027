import 'dart:convert';

import 'dart:io';

import 'package:vakildesk/ecourts/policies/workflow_lab.dart';

void main() {
  const workload = Workload();
  stdout.writeln(
    jsonEncode({
      'synthetic': true,
      'inputs': workload.parameters,
      'retrieval': retrievalTrial(),
      'policies': {
        for (final r in workload.compare()) r.strategy.name: r.metrics,
      },
    }),
  );
}
