import {test} from 'node:test';
import assert from 'node:assert/strict';
import {decode} from './result.mjs';

const rows = ['startup','clients','cases','reopen','accounting']
  .map(id => ({ id, status:'PASS', category:'none', ms:12 }));
const response = (items, code) => 'INSTRUMENTATION_RESULT: qa=' + JSON.stringify(items) +
  '\r\nINSTRUMENTATION_CODE: ' + code + '\r\n';

test('strict success and whitelisted fields', () => {
  assert.deepEqual(decode(response(rows.map(row => ({...row, extra:'ignored'})), -1)),
    {status:'PASS', scenarios:rows});
});
test('propagate failure and unexecuted dependents', () => {
  const failed = structuredClone(rows);
  Object.assign(failed[3], {status:'FAIL', category:'assertion'});
  Object.assign(failed[4], {status:'NOT EXECUTED', category:'prerequisite', ms:0});
  assert.deepEqual(decode(response(failed, 0)), {status:'FAIL', scenarios:failed});
  assert.equal(decode(response(failed, -1)).status, 'BLOCKED');
});
for (const [label, input, reason] of [
  ['unrelated output', 'private\n' + response(rows, -1), 'transport'],
  ['timeout', 'INSTRUMENTATION_RESULT: qa=timeout\nINSTRUMENTATION_CODE: 0', 'timeout'],
  ['missing scenario', response(rows.slice(0,4), -1), 'invalid_rows'],
  ['reordered', response(rows.toReversed(), -1), 'invalid_rows'],
  ['bad code', response(rows, 0), 'result_code'],
  ['untrusted elapsed value', response(rows, -1).replace('12', '-5'), 'invalid_rows'],
  ['malformed data', response(rows, -1).replace('12', 'invalid'), 'invalid_rows'],
]) {
  test('block ' + label, () => assert.deepEqual(decode(input), {status:'BLOCKED',scenarios:[],reason}));
}

const wire = (value, code = 0) => 'INSTRUMENTATION_RESULT: qa=' + value + '\r\nINSTRUMENTATION_CODE: ' + code;
const success = 'VD1:report:completed:1111:' + JSON.stringify(rows);

test('all legacy native stops remain distinguishable without credit', () => {
  for (const reason of ['timeout','identity','existing_database','scope','runner']) {
    assert.deepEqual(decode(wire(reason)), {status:'BLOCKED', scenarios:[], reason});
  }
  assert.equal(decode(response(rows, -1), true).reason, 'protocol');
});

test('VD1 requires a complete trace and five valid rows for success', () => {
  assert.deepEqual(decode(wire(success,-1),true), {
    status:'PASS', scenarios:rows, reason:'complete',
    trace:{stage:'completed', resumed:true, firstFrame:true, launchReturned:true, delivered:true},
  });
  for (const bits of ['0111','1011','1101','1110']) {
    assert.equal(decode(wire(success.replace('1111',bits),-1)).reason, 'protocol');
  }
  assert.equal(decode(wire(success.replace('completed','cases'),-1)).reason,'protocol');
  assert.equal(decode(wire(success)).reason,'result_code');
});

test('database timeout keeps the failed startup row and marks dependents unexecuted', () => {
  const failed = rows.map(({id},i) => i
    ? {id, status:'NOT EXECUTED', category:'prerequisite', ms:0}
    : {id, status:'FAIL', category:'timeout', ms:12000});
  const result = decode(wire('VD1:report:database_open:1111:' + JSON.stringify(failed)));
  assert.equal(result.reason,'timeout');
  assert.equal(result.status,'FAIL');
  assert.deepEqual(result.scenarios,failed);
  assert.equal(result.trace.stage,'database_open');
});

test('discard unknown, contradictory and oversized diagnostics without echoing fields', () => {
  for (const input of [wire('VD1:private:binding:1000:'), wire('VD1:scope:private:1100:'),
    wire('VD1:watchdog:binding:0000:private'), wire('VD1:scope:binding:1000:', -1),
    wire('VD1:scope:binding:1x00:'), wire('VD1:report:completed:1111:private'),
    wire(success,-1) + '\nprivate', wire('private'.repeat(600)), '']) {
    const output = decode(input,true);
    assert.equal(output.status,'BLOCKED');
    assert.deepEqual(output.scenarios,[]);
    assert.ok(!JSON.stringify(output).includes('private'));
  }
});
