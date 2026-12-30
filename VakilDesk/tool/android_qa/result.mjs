// Offline decoder for one bounded instrumentation response.
// Discard all unrecognized output. No ADB, file or log access.
const ids = ['startup', 'clients', 'cases', 'reopen', 'accounting'];
const stages = ['preflight','launch','activity','engine','channel','dart','binding','startup',
  'identity','database_open','database_ready','workspace','clients','cases','reopen','accounting','completed'];
const stops = ['identity','existing_database','launch_error','watchdog','result_timeout',
  'scope','sequence','payload','runner','missing_frame'];
const block = reason => ({status:'BLOCKED', scenarios:[], reason});

// Legacy envelopes are supported only for offline analysis. The CLI requires VD1.
export function decode(raw, requireV1 = false) {
  if (typeof raw !== 'string' || !raw.trim()) return block('empty');
  if (raw.length > 4096) return block('oversize');
  const match = /^INSTRUMENTATION_RESULT: qa=([^\r\n]*)\r?\nINSTRUMENTATION_CODE: (-1|0)$/.exec(raw.trim());
  if (!match) return block('transport');
  const [, value, code] = match;
  const envelope = /^VD1:([a-z_]+):([a-z_]+):([01]{4}):(.*)$/.exec(value);
  if (!envelope) {
    if (code === '0' && ['timeout','identity','existing_database','scope','runner'].includes(value)) {
      return block(value);
    }
    if (requireV1 || !value.startsWith('[')) return block('protocol');
    return decodeRows(value, code);
  }
  const [, reason, stage, bits, payload] = envelope;
  if (!stages.includes(stage)) return block('protocol');
  const [resumed, firstFrame, launchReturned, delivered] = [...bits].map(bit => bit === '1');
  const trace = {stage, resumed, firstFrame, launchReturned, delivered};
  if (reason !== 'report') {
    if (!stops.includes(reason) || code !== '0' || payload) return block('protocol');
    return {...block(reason), trace};
  }
  if (!resumed || !launchReturned || !delivered) return block('protocol');
  const report = decodeRows(payload, code);
  if (report.scenarios.length === 0) return {...report, trace};
  if (report.status === 'PASS' && (stage !== 'completed' || !firstFrame)) return block('protocol');
  const stopped = report.scenarios.find(row => row.status !== 'PASS');
  if (stopped && stages.indexOf(stage) < stages.indexOf(stopped.id)) return block('protocol');
  return {...report, reason: stopped?.category ?? 'complete', trace};
}

function decodeRows(payload, code) {
  const blocked = block('invalid_rows');
  let rows;
  try { rows = JSON.parse(payload); } catch { return blocked; }
  if (!Array.isArray(rows) || rows.length !== ids.length) return blocked;
  const scenarios = [];
  let stopped = false;
  for (const [i, row] of rows.entries()) {
    if (row?.id !== ids[i] || !Number.isInteger(row.ms) || row.ms < 0 || row.ms > 120000) return blocked;
    const {id, status, category, ms} = row;
    if (stopped) {
      if (status !== 'NOT EXECUTED' || category !== 'prerequisite' || ms !== 0) return blocked;
    } else if (status === 'PASS' && category === 'none') {
      // Only a contiguous prefix can succeed.
    } else if ((status === 'FAIL' && ['assertion','runtime','timeout'].includes(category)) ||
               (status === 'BLOCKED' && ['scope','prerequisite'].includes(category))) {
      stopped = true;
    } else return blocked;
    scenarios.push({ id, status, category, ms });
  }
  if ((code === '-1') === stopped) return block('result_code');
  return {status: scenarios.find(row => row.status !== 'PASS')?.status ?? 'PASS', scenarios};
}

if (import.meta.main) {
  let input = '';
  process.stdin.setEncoding('utf8');
  for await (const chunk of process.stdin) {
    input += chunk;
    if (input.length > 4096) break;
  }
  const result = decode(input, true);
  console.log(JSON.stringify(result));
  if (result.status !== 'PASS') process.exitCode = 1;
}
