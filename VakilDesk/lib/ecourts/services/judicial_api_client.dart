import '../models/judicial_case_record.dart';

abstract class JudicialApiClient {
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId});
}
