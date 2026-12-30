// Master D1, AI-assisted. Synthetic evaluation database only.
import 'dart:io';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/app_config.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/main.dart';
import 'package:vakildesk/ecourts/services/case_directory.dart';
import 'package:vakildesk/judicial_twin_service.dart';
import 'package:vakildesk/diary_migration/diary_extractor.dart';
import 'package:vakildesk/diary_migration/diary_import_service.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';

Future<Map<String,dynamic>> exercise() async {
 sqfliteFfiInit();
 databaseFactory=databaseFactoryFfiNoIsolate;
 final records=<String,dynamic>{};
 for (final mode in ['overlap','complete','approve','reject','defer']){
 final dir=await Directory.systemTemp.createTemp('d1_');
 await databaseFactory.setDatabasesPath(dir.path);
 AppConfig.overrideForTesting(AppConfig.evaluation);
 final helper=DatabaseHelper.instance;
 final db=await helper.database;
 final ws=JudicialWorkspace(directory:SyntheticDirectory(clock:()=>DateTime.utc(2026,12,22,10)));
 final checks=<String,dynamic>{};
 records[mode]=checks;
 try {
 if(mode=='overlap'){
 await db.insert('cases',{'caseNumber':'104','caseYear':2026,'clientName':'Different Fixture','courtName':demoA.court,'hearingDate':'28/12/2026','status':'Pending'});
 try {await ws.createDemo();}on StateError catch(e){checks['guard']=e.message;}
 checks['overlap refused']=(await db.query('cases')).length==1 && (await db.query('clients')).isEmpty;
 continue;
 }
 if(mode=='complete'){await ws.createDemo();}
 else{
 final draft=const DiaryExtractor().extract('Case: 104/2026\nClient: Aarav Test\nCourt: Dhule District Court (Test)\nNext hearing: 28/12/2026');
 final entry=ApprovedDiaryEntry(draft:draft,sourceFingerprint:'a'*64,entryIndex:0,createClient:true);
 final svc=DiaryImportService();
 try{await svc.importApproved([entry],approvalConfirmed:false);}on StateError {checks['cancelled import']=(await db.query('cases')).isEmpty;}
 await svc.importApproved([entry],approvalConfirmed:true);
 try{await svc.importApproved([entry],approvalConfirmed:true);}on DiaryDuplicateImportException {checks['duplicate receipt']=(await db.query('cases')).length==1;}
 await db.close();
 }
 final local=(await ws.localCases()).first;
 checks['stored']=[local['caseNumber'],local['caseYear'],local['cnrNumber']];
 checks['match']=demoA.compare(local).name;
 checks['unlinked']=local['externalCaseId']==null;
 await ws.link(1,demoA);
 final r=await ws.refresh(1);
 checks['conflicts']=r.state.conflicts;
 checks['held']=r.state.local['hearingDate']=='28/12/2026' && r.state.values['nextHearingDate']=='30/12/2026' && r.block==null && r.history.isEmpty;
 try{await ws.decide(r,ReviewAction.approve,' ');}on StateError {checks['blank reason refused']=(await ws.load(1)).history.isEmpty;}
 final act=mode=='reject'?ReviewAction.reject:mode=='defer'?ReviewAction.defer:ReviewAction.approve;
 await ws.decide(r,act,'Fictional audit');
 try{await ws.decide(r,act,'Replay');}on StateError {checks['replay refused']=true;}
 await (await helper.database).close();
 final a=await ws.load(1);
 checks['history']=[a.history.single['decisionStatus'],a.history.single['previousValue'],a.history.single['proposedValue'],a.history.single['decisionReason']];
 checks['date']=a.state.local['hearingDate'];
 checks['stored after']=[a.state.local['caseNumber'],a.state.local['caseYear'],a.state.local['cnrNumber']];
 checks['block']=a.block;
 checks['versions']=[a.state.metadata['twinVersion'],a.state.twin['twinVersion']];
 checks['remaining']=a.state.conflicts;
 final again=await helper.database;
 checks['database']=await again.getVersion()==14 && (await again.rawQuery('PRAGMA integrity_check')).single.values.single=='ok' && (await again.rawQuery('PRAGMA foreign_key_check')).isEmpty;
 if(act==ReviewAction.approve){
 final fresh=await ws.refresh(1);
 checks['refreshed']=[fresh.block,fresh.state.conflicts,fresh.history.length,fresh.state.local['hearingDate']];
 }
 }catch(e){checks['error']=e.toString();}
 finally{await (await helper.database).close();AppConfig.resetForTesting();}
 }
 return records;
}
Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();
 print('AUDIT '+jsonEncode(await exercise()));
 exit(0);
}
