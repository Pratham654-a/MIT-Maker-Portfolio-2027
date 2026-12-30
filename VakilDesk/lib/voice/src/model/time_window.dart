/// Deterministic, relative time windows supported by the command engine.
///
/// The engine never resolves these to absolute dates by itself. Resolution is
/// the responsibility of a caller-supplied clock at the application boundary.
enum TimeWindow {
  upcoming('upcoming'),
  today('today'),
  tomorrow('tomorrow'),
  thisWeek('this_week');

  const TimeWindow(this.code);

  /// Stable machine-readable code used in action plans and tests.
  final String code;
}
