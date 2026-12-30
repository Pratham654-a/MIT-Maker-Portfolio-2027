import 'dart:convert';
import 'package:vakildesk/ecourts/services/case_directory.dart';
import 'package:vakildesk/diary_migration/diary_extractor.dart';
String comparisonValue(String field, String value) {
  final text = value.trim();
  if (field == 'cnrNumber') return text.toUpperCase();
  if (field != 'nextHearingDate') return text;
  final m = RegExp(r'^(\d{1,4})[-/.](\d{1,2})[-/.](\d{1,4})(?:[T ].*)?$')
      .firstMatch(text);
  if (m == null) return text;
  final iso = m[1]!.length == 4;
  final y = int.parse(m[iso ? 1 : 3]!);
  final d = int.parse(m[iso ? 3 : 1]!);
  final month = int.parse(m[2]!);
  final date = DateTime.utc(y, month, d);
  return date.year == y && date.month == month && date.day == d
      ? _date(date)
      : text;
}

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _stamp(DateTime time) => time.toUtc().toIso8601String();
typedef _Row = Map<String, Object?>;

List<String> _conflicts(_Row local, Map<String, String> fields) {
  final conflicts = <String>[];
  for (final e in fields.entries) {
    final value =
        local[e.key == 'nextHearingDate' ? 'hearingDate' : e.key] as String?;
    if (value != null &&
        value.trim().isNotEmpty &&
        comparisonValue(e.key, value) != comparisonValue(e.key, e.value)) {
      conflicts.add(e.key);
    }
  }
  return conflicts;
}

enum DifferenceKind { changed, formatting, missing, stale, identity, duplicate }

class JudicialDifference {
  final String field, current, proposed, action;
  final DifferenceKind kind;
  const JudicialDifference(
    this.field,
    this.current,
    this.proposed,
    this.kind,
    this.action,
  );
}

List<JudicialDifference> compareEvidence(
  Map<String, String> local,
  Map<String, String> incoming, {
  Map<String, String> previous = const {},
  bool stale = false,
}) {
  final differences = <JudicialDifference>[];
  for (final field in {...local.keys, ...incoming.keys, ...previous.keys}) {
    final old = local[field] ?? previous[field] ?? '';
    final next = incoming[field] ?? '';
    if (old == next && next.isEmpty) continue;
    final id = {
      'caseNumber',
      'courtName',
      'cnrNumber',
      'externalCaseId',
    }.contains(field);
    final a = CaseQuery.parse(old), b = CaseQuery.parse(next);
    final equivalent = field == 'caseNumber' && a != null && b != null
        ? a.number == b.number &&
              a.year == b.year &&
              (a.type == b.type || a.type == null || b.type == null)
        : canonical(comparisonValue(field, old)) ==
              canonical(comparisonValue(field, next));
    final kind = next.trim().isEmpty
        ? DifferenceKind.missing
        : stale
        ? DifferenceKind.stale
        : old == next
        ? DifferenceKind.duplicate
        : equivalent
        ? DifferenceKind.formatting
        : id
        ? DifferenceKind.identity
        : DifferenceKind.changed;
    differences.add(
      JudicialDifference(field, old, next, kind, switch (kind) {
        DifferenceKind.identity =>
          'Identity conflict. Stop and check the source.',
        DifferenceKind.changed =>
          field == 'nextHearingDate'
              ? 'Schedule change. Check clashes before deciding.'
              : 'Review manually. Local value retained.',
        DifferenceKind.missing =>
          'Source omitted this field. Retain previous information.',
        DifferenceKind.stale => 'Refresh before review.',
        DifferenceKind.duplicate => 'Already recorded. No update.',
        DifferenceKind.formatting => 'Equivalent presentation. No update.',
      }),
    );
  }
  return differences;
}

void main(){
 final r=jsonDecode(r'''{"id": 1, "caseNumber": "104", "clientName": "Aarav Test", "courtName": "Dhule District Court (Test)", "hearingDate": "28/12/2026", "status": "Pending", "clientId": null, "archivedAt": null, "caseType": "", "caseYear": 2026, "cnrNumber": null}''') as Map<String,dynamic>;
 final tests=<String,bool>{};
 void check(String id,bool b){tests[id]=b;}
 MatchState match(Object? n,Object? y)=>demoA.compare({...r,'caseNumber':n,'caseYear':y});
 const strong=MatchState.strong;
 check('sqlite split',demoA.compare(r)==strong);
 check('combined',match('104/2026',null)==strong);
 check('spaces',match(' 104  / 2026 ',2026)==strong);
 check('leading zeros',match('000104',2026)==strong);
 check('missing year',match('104',null)==MatchState.insufficient);
 check('short year',match('104',26)!=strong);
 check('invalid year',match('104/0000',2026)!=strong);
 check('string year refused for split',match('104','2026')!=strong);
 check('conflicting year',match('104/2026',2025)==MatchState.conflicting);
 check('other number',match('105',2026)!=strong);
 check('wrong type',match('CIV 104',2026)!=strong);
 check('wrong link',demoA.compare(r,linked:demoB.id)==MatchState.conflicting);
 check('linked',demoA.compare(r,linked:demoA.id)==MatchState.verified);
 check('other court',demoA.compare({...r,'courtName':'Other'})!=strong);
 check('no party',demoA.compare({...r,'clientName':''})==MatchState.insufficient);
 check('incorrect candidate',syntheticRegister[2].compare(r)!=strong);
 final dir=SyntheticDirectory();
 check('ambiguous',dir.search('104/2026').outcome==Lookup.ambiguous);
 check('court filter',dir.search('104/2026',court:demoA.court).candidates.single.id==demoA.id);
 check('duplicate same details',SyntheticDirectory(records:[demoA,RegistryCase('SECOND',demoA.number,demoA.court,demoA.jurisdiction,demoA.type,demoA.party,30)]).search('104/2026').outcome==Lookup.ambiguous);
 for(final sep in ['-','.','/']){
 final d=const DiaryExtractor().extract('Case: 104${sep}2026');
 check('diary $sep',match(d.caseNumber,d.caseYear)==strong);
 check('query $sep',(CaseQuery.parse('104${sep}2026')!=null)==(sep=='/'));}
 final v={'caseNumber':demoA.number,'nextHearingDate':'30/12/2026'};
 check('sync flags date only',_conflicts(r,v).join(',')=='nextHearingDate');
 final local={'caseNumber':r['caseNumber'] as String,'nextHearingDate':r['hearingDate'] as String};
 final ds=compareEvidence(local,v);
 check('review identity consistent',!ds.any((d)=>d.kind==DifferenceKind.identity));
 check('review date changed',ds.last.kind==DifferenceKind.changed);
 check('stale',compareEvidence(local,v,stale:true).last.kind==DifferenceKind.stale);
 print(jsonEncode(tests));}