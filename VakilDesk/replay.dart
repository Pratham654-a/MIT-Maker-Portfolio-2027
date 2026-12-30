// Master C independent checks. All input is invented. No Flutter, SQLite or device.
import 'dart:convert';
import 'package:vakildesk/diary_migration/diary_extractor.dart';
import 'package:vakildesk/ecourts/services/case_directory.dart';
import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/policies/workflow_lab.dart';
import 'package:vakildesk/ecourts/policies/hearing_aware_refresh_policy.dart';
import 'package:vakildesk/ecourts/policies/failure_aware_refresh_policy.dart';

Future<void> main() async {
  final checks = <String,bool>{};
  const parse = DiaryExtractor();
  final draft = parse.extract('Case: 104/2026\nClient: Aarav Test\nCourt: Dhule District Court (Test)\nNext hearing: 28/12/2026');
  final date = draft.hearingDate;
  checks['split fields'] = draft.caseNumber == '104' && draft.caseYear == 2026;
  checks['party and court'] = draft.clientName == demoA.party && draft.courtName == demoA.court;
  checks['local date'] = date?.year == 2026 && date?.month == 12 && date?.day == 28;
  checks['Devanagari digits'] = DiaryExtractor.normalizeDigits('१०४/२०२६') == '104/2026';
  checks['invalid calendar'] = parse.extract('Next hearing: 31/02/2026').hearingDate == null;
  final now = DateTime.utc(2026,12,26);
  final directory = SyntheticDirectory(clock: () => now);
  checks['ambiguous bare'] = directory.search('104').candidates.length == 3;
  checks['ambiguous year'] = directory.search('104/2026').candidates.length == 2;
  checks['unique qualified'] = directory.search('rcc 104/2026').candidates.single.id == 'TEST-CASE-104-2026';
  checks['invalid'] = directory.search('0').outcome == Lookup.invalid;
  // Mirror the reviewed fields in diary_import_service.dart:146-156. No database is written.
  final local = <String,Object?>{'caseNumber':draft.caseNumber.trim(), 'caseYear':draft.caseYear,
    'caseType':draft.caseType,'clientName':draft.clientName,'courtName':draft.courtName};
  final raw = demoA.compare(local);
  final reviewed = {...local, 'caseNumber':'104/2026'};
  checks['unmodified diary fields eligible for link'] = raw == MatchState.strong;
  checks['explicit full number eligible'] = demoA.compare(reviewed) == MatchState.strong;
  checks['linked identity'] = demoA.compare(reviewed,linked:demoA.id) == MatchState.verified;
  checks['wrong party refused'] = demoA.compare({...reviewed,'clientName':'Different Fixture'}) == MatchState.conflicting;
  final record = await directory.fetchCase(externalCaseId:demoA.id);
  final d = record.nextHearingDate;
  checks['synthetic source date'] = d?.year==2026 && d?.month==12 && d?.day==30 && d?.day!=date?.day;
  checks['one day refresh'] = const HearingAwareRefreshPolicy().evaluate(record,referenceDate:DateTime.utc(2026,12,29)).ttl == const Duration(hours:1);
  const policy = FailureAwareRefreshPolicy();
  checks['retry delay'] = policy.evaluate(failure:const ApiFailure(type:ApiFailureType.timeout,message:'fixture'),consecutiveFailures:3,failedAt:now).retryDelay == const Duration(seconds:120);
  checks['no forbidden retry'] = !policy.evaluate(failure:const ApiFailure(type:ApiFailureType.forbidden,message:'fixture'),consecutiveFailures:1,failedAt:now).retryAllowed;
  checks['zero budget'] = const Workload(credits:0).compare().every((r)=>r.metrics['requests']==0);
  checks['lab backoff'] = const RefreshPlanner(Strategy.resilient).plan([const RefreshInput(id:1,daysUntil:1,age:7,failures:1,daysSinceAttempt:1)],credits:2,cycleLimit:2).single.backoff;
  String run() => jsonEncode(const Workload().compare().map((r)=>r.metrics).toList());
  checks['repeatability'] = run()==run();
  print(jsonEncode({'synthetic':true,'number':draft.caseNumber,'year':draft.caseYear,'rawMatch':raw.name,
    'reviewedMatch':demoA.compare(reviewed).name,'localDay':date?.day,'sourceDay':d?.day,
    'passed':checks.values.where((v)=>v).length,'failed':checks.values.where((v)=>!v).length,'checks':checks}));
  if (checks.containsValue(false)) throw StateError('One or more checks failed. Preserve the output.');
}
