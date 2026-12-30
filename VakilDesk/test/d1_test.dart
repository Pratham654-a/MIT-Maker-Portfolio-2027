import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import '../workflow.dart' as audit;
void main(){
 test('import, overlap, review and persistence',() async{
 final rows=await audit.exercise();
 print('AUDIT '+jsonEncode(rows));
 expect(rows['overlap']['overlap refused'],isTrue);
 for(final mode in ['complete','approve','reject','defer']){
 final r=rows[mode];
 expect(r['error'],isNull);
 expect(r['stored'],mode=='complete'?['104/2026',null,null]:['104',2026,null]);
 expect(r['stored after'],r['stored']);
 expect(r['match'],'strong');
 expect(r['history'],[mode=='defer'?'Deferred':mode=='reject'?'Rejected':'Approved','28/12/2026','30/12/2026','Fictional audit']);
 expect(r['date'],mode=='reject'||mode=='defer'?'28/12/2026':'30/12/2026');
 for(final name in ['unlinked','held','blank reason refused','replay refused','database',if(mode!='complete') ...['cancelled import','duplicate receipt']]){
 expect(r[name],isTrue,reason:name);
 }
 }
 });
}
