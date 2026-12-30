/**
 * Independent privacy-boundary verification for Jai Hind Learning (commit 978ac2d).
 *
 * Added during portfolio preparation (30 Dec 2026). This is NOT
 * part of the original repository's test suite. It applies the repository's real
 * migration SQL to an in-memory PGlite (PostgreSQL WASM) database, seeds only
 * invented people and two unrelated families, then exercises the attendance and
 * family-messaging privacy boundaries through the same RLS policies and RPCs the
 * application uses. No hosted service, no credentials, no network.
 *
 * Run from the repository root:
 *   npx tsx verification/privacy-check.ts [output.json]
 */
import assert from "node:assert/strict";
import { readFile, writeFile } from "node:fs/promises";
import { PGlite, type Transaction } from "@electric-sql/pglite";

type Check = {
  id: string;
  description: string;
  actor: string;
  expected: string;
  actual: string;
  status: "pass" | "fail";
  errorCode?: string;
  sourceRefs: string[];
};

const checks: Check[] = [];
function record(check: Check) {
  checks.push(check);
  const mark = check.status === "pass" ? "PASS" : "FAIL";
  console.log(`[${mark}] ${check.id} · ${check.actor} · expected ${check.expected} · actual ${check.actual}`);
}

const MIGRATIONS = [
  "202612100001_learning.sql",
  "202612100002_school_backend.sql",
  "202612100003_stream_curriculum.sql",
  "202612100004_school_community.sql",
  "202612100005_batch7_attendance_admin.sql",
  "202612100006_advanced_classroom_secretary.sql",
  "202612100007_messenger.sql",
];

// Deterministic UUIDs reserved for fictional fixtures.
const uuid = (prefix: string, n: number) => `${prefix}-0000-4000-8000-${String(n).padStart(12, "0")}`;
const school = uuid("11111111", 1);
const otherSchool = uuid("11111111", 2);
const ids = {
  admin: uuid("22222222", 1),
  teacher: uuid("22222222", 2),
  studentA: uuid("22222222", 3),
  parentA: uuid("22222222", 4),
  studentB: uuid("22222222", 5),
  parentB: uuid("22222222", 6),
  otherTeacher: uuid("22222222", 7),
  otherAdmin: uuid("22222222", 8),
  otherStudent: uuid("22222222", 9),
};
const classA = uuid("33333333", 1);
const classB = uuid("33333333", 2);

const ATTENDANCE_DATE = "2026-12-10";
const MESSAGE_BODY = "Synthetic notice: Please bring the mathematics notebook tomorrow.";

function pgErrorCode(error: unknown): string | undefined {
  if (typeof error === "object" && error !== null && "code" in error) return String((error as { code: unknown }).code);
  return undefined;
}

async function expectRejected(
  action: string,
  expectedCode: string,
  fn: () => Promise<unknown>
): Promise<{ rejected: boolean; code?: string }> {
  try {
    await fn();
    return { rejected: false };
  } catch (error) {
    return { rejected: true, code: pgErrorCode(error) };
  }
}

async function main() {
  const outputPath = process.argv[2] ?? "verification-output.json";
  const db = new PGlite();

  await db.exec(`
    create role anon;
    create role authenticated;
    create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    grant usage on schema auth to authenticated, anon;
  `);
  for (const file of MIGRATIONS) {
    await db.exec(await readFile(`supabase/migrations/${file}`, "utf8"));
  }

  const allUsers = [
    ids.admin, ids.teacher, ids.studentA, ids.parentA, ids.studentB, ids.parentB,
    ids.otherTeacher, ids.otherAdmin, ids.otherStudent,
  ];
  for (const id of allUsers) await db.query("insert into auth.users values ($1)", [id]);

  await db.query(
    "insert into public.schools (id, name) values ($1, 'Godavari Valley Demo School (synthetic)'), ($2, 'Other Synthetic School')",
    [school, otherSchool]
  );
  await db.query(
    `insert into public.school_profiles (id, school_id, role, display_name) values
      ($1,$10,'admin','Nikhil Jadhav'),
      ($2,$10,'teacher','Meera Deshmukh'),
      ($3,$10,'student','Aarav Kulkarni'),
      ($4,$10,'parent','Anaya Kulkarni'),
      ($5,$10,'student','Sana Pawar'),
      ($6,$10,'parent','Rohan Pawar'),
      ($7,$11,'teacher','Other School Teacher'),
      ($8,$11,'admin','Other School Admin'),
      ($9,$11,'student','Other School Student')`,
    [ids.admin, ids.teacher, ids.studentA, ids.parentA, ids.studentB, ids.parentB,
      ids.otherTeacher, ids.otherAdmin, ids.otherStudent, school, otherSchool]
  );
  await db.query(
    "insert into public.classrooms (id, school_id, grade, name) values ($1,$3,8,'A'), ($2,$4,8,'B')",
    [classA, classB, school, otherSchool]
  );
  await db.query(
    `insert into public.classroom_members (school_id, classroom_id, profile_id, role) values
      ($1,$3,$4,'teacher'), ($1,$3,$5,'student'), ($1,$3,$6,'student'),
      ($2,$7,$8,'teacher'), ($2,$7,$9,'student')`,
    [school, otherSchool, classA, ids.teacher, ids.studentA, ids.studentB,
      classB, ids.otherTeacher, ids.otherStudent]
  );
  // Two unrelated families in the same class: each parent is linked only to their own child.
  await db.query(
    "insert into public.parent_students (school_id, parent_id, student_id) values ($1,$2,$3), ($1,$4,$5)",
    [school, ids.parentA, ids.studentA, ids.parentB, ids.studentB]
  );

  const as = <T>(user: string | null, fn: (tx: Transaction) => Promise<T>) =>
    db.transaction(async tx => {
      await tx.exec(user ? "set local role authenticated" : "set local role anon");
      if (user) await tx.query("select set_config('request.jwt.claim.sub', $1, true)", [user]);
      return fn(tx);
    });

  // ---------------------------------------------------------------- schema evidence
  const rls = await db.query<{ relname: string; relrowsecurity: boolean }>(
    `select c.relname, c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace
     where n.nspname='public' and c.relname in ('attendance_records','attendance_notifications','attendance_audit_history')`
  );
  const policies = await db.query<{ tablename: string; policyname: string }>(
    `select tablename, policyname from pg_policies
     where schemaname='public' and tablename in ('attendance_records','attendance_notifications','attendance_audit_history')
     order by tablename, policyname`
  );
  const privileges = await db.query<{ priv: string; allowed: boolean }>(
    `select p as priv, has_table_privilege('authenticated','public.attendance_records',p) as allowed
     from unnest(array['SELECT','INSERT','UPDATE','DELETE']) p`
  );
  record({
    id: "schema-rls-enabled",
    description: "Row Level Security is enabled on the attendance tables and only SELECT is granted to authenticated users.",
    actor: "schema inspection",
    expected: "RLS enabled on all three attendance tables; authenticated has SELECT only",
    actual: `RLS=${rls.rows.map(r => `${r.relname}:${r.relrowsecurity}`).join(",")}; privileges=${privileges.rows.map(r => `${r.priv}:${r.allowed}`).join(",")}; policies=${policies.rows.map(p => `${p.tablename}.${p.policyname}`).join(",")}`,
    status:
      rls.rows.length === 3 && rls.rows.every(r => r.relrowsecurity) &&
      privileges.rows.find(p => p.priv === "SELECT")?.allowed === true &&
      privileges.rows.filter(p => p.priv !== "SELECT").every(p => p.allowed === false)
        ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:873-894 (attendance RLS policies)",
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:849-862 (grants: SELECT only)",
    ],
  });

  // ---------------------------------------------------------------- attendance flow
  const markResult = await as(ids.teacher, tx =>
    tx.query<{ count: number }>(
      "select public.mark_attendance_bulk($1::uuid, $2::date, 'daily', '', 0::smallint, $3::jsonb, null) as count",
      [classA, ATTENDANCE_DATE, JSON.stringify([
        { student_id: ids.studentA, status: "absent", note: "Synthetic: unwell" },
        { student_id: ids.studentB, status: "present", note: "" },
      ])]
    )
  );
  const markedCount = Number(markResult.rows[0].count);
  record({
    id: "teacher-marks-attendance",
    description: "Class teacher marks daily attendance for the synthetic Class 8-A roster.",
    actor: "Teacher Meera Deshmukh (Class 8-A)",
    expected: "RPC succeeds and writes 2 records",
    actual: `RPC returned ${markedCount} records written for ${ATTENDANCE_DATE}`,
    status: markedCount === 2 ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:161-247 (mark_attendance_bulk)",
      "app/school/admin-actions.ts:66-104 (markSchoolAttendance server action)",
    ],
  });

  const targetRow = await db.query<{
    id: string; student_id: string; attendance_date: string; scope_type: string; status: string; note: string;
  }>(
    `select id, student_id, attendance_date::text as attendance_date, scope_type, status, note
     from public.attendance_records where classroom_id=$1 and student_id=$2 and attendance_date=$3 and scope_type='daily'`,
    [classA, ids.studentA, ATTENDANCE_DATE]
  );
  const target = targetRow.rows[0];
  assert.ok(target, "synthetic attendance record was not created");
  console.log(`Target record: ${target.id} · student ${target.student_id} · ${target.attendance_date} · ${target.status}`);

  const teacherRead = await as(ids.teacher, tx =>
    tx.query("select id, student_id, attendance_date::text, status, note from public.attendance_records where id=$1", [target.id])
  );
  record({
    id: "teacher-reads-record",
    description: "The class teacher reads the record back through RLS.",
    actor: "Teacher Meera Deshmukh",
    expected: "1 row, exact target record, status absent",
    actual: `${teacherRead.rows.length} row(s); id matches=${teacherRead.rows[0]?.id === target.id}; status=${teacherRead.rows[0]?.status}`,
    status: teacherRead.rows.length === 1 && teacherRead.rows[0]?.id === target.id && teacherRead.rows[0]?.status === "absent" ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:873-879 (attendance_visible policy)",
      "app/school/page.tsx:76 (attendance_records select)",
    ],
  });

  const linkedParentRead = await as(ids.parentA, tx =>
    tx.query<{ id: string; student_id: string; attendance_date: string; status: string; note: string }>(
      "select id, student_id, attendance_date::text as attendance_date, status, note from public.attendance_records where id=$1", [target.id]
    )
  );
  const linkedNotification = await as(ids.parentA, tx =>
    tx.query<{ id: string; student_id: string; message: string; is_read: boolean }>(
      "select id, student_id, message, is_read from public.attendance_notifications where student_id=$1", [ids.studentA]
    )
  );
  const linkedMatch = linkedParentRead.rows.length === 1 && linkedParentRead.rows[0].id === target.id &&
    linkedParentRead.rows[0].student_id === ids.studentA && linkedParentRead.rows[0].status === "absent" &&
    linkedParentRead.rows[0].attendance_date === ATTENDANCE_DATE;
  record({
    id: "linked-parent-sees-same-record",
    description: "Parent Anaya Kulkarni (Family A, linked to Aarav) reads the exact same attendance record and absence notification.",
    actor: "Parent Anaya Kulkarni (Family A)",
    expected: "1 attendance row with the same ID and status; 1 absence notification",
    actual: `${linkedParentRead.rows.length} attendance row(s); sameId=${linkedParentRead.rows[0]?.id === target.id}; status=${linkedParentRead.rows[0]?.status}; notificationRows=${linkedNotification.rows.length}`,
    status: linkedMatch && linkedNotification.rows.length === 1 ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:873-894",
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:234-243 (absence notification insert)",
      "app/school/operations.tsx:262-264 (parent scoping in UI)",
    ],
  });

  const unrelatedParentRead = await as(ids.parentB, tx =>
    tx.query("select id, student_id, attendance_date::text, status from public.attendance_records where id=$1", [target.id])
  );
  const unrelatedParentAll = await as(ids.parentB, tx =>
    tx.query<{ id: string; student_id: string }>("select id, student_id from public.attendance_records")
  );
  const unrelatedParentOtherChild = await as(ids.parentB, tx =>
    tx.query("select id from public.attendance_records where student_id=$1", [ids.studentA])
  );
  record({
    id: "unrelated-parent-denied-same-record",
    description: "Parent Rohan Pawar (Family B, linked only to Sana) tries to read Aarav's exact attendance record by its known ID. RLS filters it out (empty result, not an error).",
    actor: "Parent Rohan Pawar (Family B)",
    expected: "0 rows for Aarav's record; own child's record still visible (1 row)",
    actual: `direct id lookup=${unrelatedParentRead.rows.length} row(s); any Aarav record=${unrelatedParentOtherChild.rows.length}; all visible records=${unrelatedParentAll.rows.length} (own child ${unrelatedParentAll.rows.every(r => r.student_id === ids.studentB) ? "only" : "LEAK"})`,
    status: unrelatedParentRead.rows.length === 0 && unrelatedParentOtherChild.rows.length === 0 &&
      unrelatedParentAll.rows.length === 1 && unrelatedParentAll.rows[0].student_id === ids.studentB ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:873-879",
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:38-48 (parent_students link table)",
    ],
  });

  // Check both directions without a child filter, just as a family dashboard would.
  const familyA = await as(ids.parentA, tx =>
    tx.query<{ id: string; student_id: string }>("select id, student_id from public.attendance_records")
  );
  record({
    id: "reciprocal-family-isolation",
    description: "Each family lists attendance for the same class without filtering by student.",
    actor: "Both parents",
    expected: "One distinct record per family, each for its own child",
    actual: `Family A rows=${familyA.rows.length}, Family B rows=${unrelatedParentAll.rows.length}`,
    status: familyA.rows.length === 1 && familyA.rows[0].id === target.id &&
      familyA.rows[0].student_id === ids.studentA && unrelatedParentAll.rows.length === 1 &&
      unrelatedParentAll.rows[0].student_id === ids.studentB &&
      unrelatedParentAll.rows[0].id !== target.id ? "pass" : "fail",
    sourceRefs: ["supabase/migrations/202612100005_batch7_attendance_admin.sql:873-879"],
  });

  const unrelatedNotificationRead = await as(ids.parentB, tx =>
    tx.query("select * from public.attendance_notifications where student_id=$1", [ids.studentA])
  );
  const notificationId = linkedNotification.rows[0]?.id;
  const markOtherNotification = await expectRejected("mark_attendance_notification_read as unrelated parent", "42501", () =>
    as(ids.parentB, tx => tx.query("select public.mark_attendance_notification_read($1)", [notificationId]))
  );
  record({
    id: "unrelated-parent-denied-notification",
    description: "The unrelated parent cannot read or mark-read Family A's absence notification.",
    actor: "Parent Rohan Pawar (Family B)",
    expected: "0 notification rows; RPC raises SQLSTATE 42501",
    actual: `select=${unrelatedNotificationRead.rows.length} row(s); RPC rejected=${markOtherNotification.rejected} code=${markOtherNotification.code}`,
    status: unrelatedNotificationRead.rows.length === 0 && markOtherNotification.rejected && markOtherNotification.code === "42501" ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:889-894",
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:249-260 (mark_attendance_notification_read)",
    ],
  });

  const parentUpdateAttempt = await expectRejected("parent update attendance", "42501", () =>
    as(ids.parentA, tx => tx.query("update public.attendance_records set status='present' where id=$1", [target.id]))
  );
  const parentInsertAttempt = await expectRejected("parent insert attendance", "42501", () =>
    as(ids.parentB, tx => tx.query(
      "insert into public.attendance_records (school_id, classroom_id, student_id, attendance_date, status) values ($1,$2,$3,$4,'present')",
      [school, classA, ids.studentA, "2026-12-11"]
    ))
  );
  record({
    id: "parents-cannot-write-attendance",
    description: "A linked parent cannot update or insert attendance rows directly; only teachers/administrators through the RPC can.",
    actor: "Parents (Family A and Family B)",
    expected: "Both writes rejected with SQLSTATE 42501",
    actual: `update rejected=${parentUpdateAttempt.rejected} code=${parentUpdateAttempt.code}; insert rejected=${parentInsertAttempt.rejected} code=${parentInsertAttempt.code}`,
    status: parentUpdateAttempt.rejected && parentUpdateAttempt.code === "42501" &&
      parentInsertAttempt.rejected && parentInsertAttempt.code === "42501" ? "pass" : "fail",
    sourceRefs: ["supabase/migrations/202612100005_batch7_attendance_admin.sql:849-862"],
  });

  const otherSchoolTeacherRead = await as(ids.otherTeacher, tx =>
    tx.query("select id from public.attendance_records where id=$1", [target.id])
  );
  const otherSchoolTeacherMark = await expectRejected("other school teacher mark attendance", "42501", () =>
    as(ids.otherTeacher, tx =>
      tx.query("select public.mark_attendance_bulk($1::uuid,$2::date,'daily','',0::smallint,$3::jsonb,null)",
        [classA, "2026-12-11", JSON.stringify([{ student_id: ids.studentA, status: "present" }])])
    )
  );
  record({
    id: "cross-school-teacher-denied",
    description: "A teacher from another school cannot read the record or mark attendance in School A's classroom.",
    actor: "Other School Teacher",
    expected: "0 rows; RPC raises 42501",
    actual: `select=${otherSchoolTeacherRead.rows.length} row(s); RPC rejected=${otherSchoolTeacherMark.rejected} code=${otherSchoolTeacherMark.code}`,
    status: otherSchoolTeacherRead.rows.length === 0 && otherSchoolTeacherMark.rejected && otherSchoolTeacherMark.code === "42501" ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100002_school_backend.sql:117-120 (teaches)",
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:182-185",
    ],
  });

  const classmateRead = await as(ids.studentB, tx =>
    tx.query("select id from public.attendance_records where id=$1", [target.id])
  );
  const ownRecordRead = await as(ids.studentA, tx =>
    tx.query("select id from public.attendance_records where id=$1", [target.id])
  );
  record({
    id: "students-scoped-to-own-record",
    description: "Aarav sees his own record; classmate Sana does not see it.",
    actor: "Students Aarav Kulkarni and Sana Pawar",
    expected: "Aarav 1 row; Sana 0 rows for Aarav's record ID",
    actual: `Aarav=${ownRecordRead.rows.length}; Sana=${classmateRead.rows.length}`,
    status: ownRecordRead.rows.length === 1 && classmateRead.rows.length === 0 ? "pass" : "fail",
    sourceRefs: ["supabase/migrations/202612100005_batch7_attendance_admin.sql:873-879"],
  });

  // Observed edge case: correction without a reason is rejected; with a reason it is audited.
  const correctionWithoutReason = await expectRejected("correction without reason", "22023", () =>
    as(ids.teacher, tx =>
      tx.query("select public.mark_attendance_bulk($1::uuid,$2::date,'daily','',0::smallint,$3::jsonb,null)",
        [classA, ATTENDANCE_DATE, JSON.stringify([{ student_id: ids.studentA, status: "present", note: "" }])])
    )
  );
  const correctionWithReason = await as(ids.teacher, tx =>
    tx.query("select public.mark_attendance_bulk($1::uuid,$2::date,'daily','',0::smallint,$3::jsonb,$4) as count",
      [classA, ATTENDANCE_DATE, JSON.stringify([{ student_id: ids.studentA, status: "late", note: "Synthetic: late slip" }]), "Synthetic correction reason"])
  );
  const auditForParentA = await as(ids.parentA, tx =>
    tx.query<{ attendance_id: string; previous_status: string; new_status: string; reason: string }>(
      "select attendance_id, previous_status, new_status, reason from public.attendance_audit_history where attendance_id=$1", [target.id]
    )
  );
  const auditForParentB = await as(ids.parentB, tx =>
    tx.query("select id from public.attendance_audit_history where attendance_id=$1", [target.id])
  );
  record({
    id: "correction-requires-reason-and-audits",
    description: "Edge case: a teacher changing a recorded status without a reason is rejected (22023); with a reason it succeeds and the audit row is visible only to the linked family.",
    actor: "Teacher Meera Deshmukh, Parent Anaya, Parent Rohan",
    expected: "no-reason correction rejected 22023; reasoned correction writes 1 audit row; linked parent sees 1; unrelated parent sees 0",
    actual: `no-reason rejected=${correctionWithoutReason.rejected} code=${correctionWithoutReason.code}; reasoned rows=${Number(correctionWithReason.rows[0].count)}; audit linked=${auditForParentA.rows.length}; audit unrelated=${auditForParentB.rows.length}`,
    status: correctionWithoutReason.rejected && correctionWithoutReason.code === "22023" &&
      Number(correctionWithReason.rows[0].count) === 1 && auditForParentA.rows.length === 1 && auditForParentB.rows.length === 0 ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:210-226",
      "supabase/migrations/202612100005_batch7_attendance_admin.sql:881-887 (attendance_audit_visible)",
    ],
  });

  // ---------------------------------------------------------------- family messaging flow
  const familyRoomResult = await as(ids.admin, tx =>
    tx.query<{ v: { room: string } }>("select public.messenger('family', $1::jsonb) as v",
      [JSON.stringify({ parent: ids.parentA, student: ids.studentA, staff: ids.teacher })])
  );
  const familyRoom = familyRoomResult.rows[0].v.room;
  assert.ok(familyRoom, "family room was not created");
  const sendResult = await as(ids.teacher, tx =>
    tx.query<{ v: { id: string; state: string } }>("select public.messenger('send', $1::jsonb) as v",
      [JSON.stringify({ room: familyRoom, nonce: uuid("44444444", 1), body: MESSAGE_BODY })])
  );
  const messageId = sendResult.rows[0].v.id;
  record({
    id: "teacher-sends-family-message",
    description: "Administrator provisions a Family A room (parent + student + class teacher); the teacher sends a message.",
    actor: "Administrator Nikhil Jadhav / Teacher Meera Deshmukh",
    expected: "Room created; send returns state 'sent'",
    actual: `room=${familyRoom}; messageId=${messageId}; state=${sendResult.rows[0].v.state}`,
    status: sendResult.rows[0].v.state === "sent" ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100007_messenger.sql:2-34 (messenger_rooms / messenger_access)",
      "supabase/migrations/202612100007_messenger.sql:134-150 (family room provisioning)",
      "supabase/migrations/202612100007_messenger.sql:189-224 (send)",
    ],
  });

  type Message = { id: string; author: string; body: string };
  const linkedHistory = await as(ids.parentA, tx =>
    tx.query<{ v: Message[] }>("select public.messenger('history', $1::jsonb) as v", [JSON.stringify({ room: familyRoom })])
  );
  const linkedRooms = await as(ids.parentA, tx =>
    tx.query<{ v: { id: string }[] }>("select public.messenger('rooms', '{}'::jsonb) as v")
  );
  record({
    id: "linked-parent-reads-family-message",
    description: "Linked parent Anaya reads the family conversation and sees the teacher's message.",
    actor: "Parent Anaya Kulkarni (Family A)",
    expected: "1 message with matching body and author 'Meera Deshmukh'; room appears in rooms list",
    actual: `history=${linkedHistory.rows[0].v.length} message(s); bodyMatches=${linkedHistory.rows[0].v[0]?.body === MESSAGE_BODY}; author=${linkedHistory.rows[0].v[0]?.author}; roomListed=${linkedRooms.rows[0].v.some(r => r.id === familyRoom)}`,
    status: linkedHistory.rows[0].v.length === 1 && linkedHistory.rows[0].v[0].body === MESSAGE_BODY &&
      linkedHistory.rows[0].v[0].author === "Meera Deshmukh" && linkedRooms.rows[0].v.some(r => r.id === familyRoom) ? "pass" : "fail",
    sourceRefs: ["supabase/migrations/202612100007_messenger.sql:13-34", "supabase/migrations/202612100007_messenger.sql:161-175"],
  });

  const unrelatedHistory = await expectRejected("unrelated parent family history", "42501", () =>
    as(ids.parentB, tx => tx.query("select public.messenger('history', $1::jsonb)", [JSON.stringify({ room: familyRoom })]))
  );
  const unrelatedSend = await expectRejected("unrelated parent family send", "42501", () =>
    as(ids.parentB, tx => tx.query("select public.messenger('send', $1::jsonb)",
      [JSON.stringify({ room: familyRoom, nonce: uuid("44444444", 2), body: "Synthetic attempt by unrelated parent." })]))
  );
  const unrelatedRooms = await as(ids.parentB, tx =>
    tx.query<{ v: { id: string }[] }>("select public.messenger('rooms', '{}'::jsonb) as v")
  );
  record({
    id: "unrelated-parent-denied-family-message",
    description: "Unrelated parent Rohan cannot read or write Family A's conversation and does not see the room in his list.",
    actor: "Parent Rohan Pawar (Family B)",
    expected: "history 42501; send 42501; room absent from rooms list",
    actual: `history rejected=${unrelatedHistory.rejected} code=${unrelatedHistory.code}; send rejected=${unrelatedSend.rejected} code=${unrelatedSend.code}; roomListed=${unrelatedRooms.rows[0].v.some(r => r.id === familyRoom)}`,
    status: unrelatedHistory.rejected && unrelatedHistory.code === "42501" &&
      unrelatedSend.rejected && unrelatedSend.code === "42501" && !unrelatedRooms.rows[0].v.some(r => r.id === familyRoom) ? "pass" : "fail",
    sourceRefs: ["supabase/migrations/202612100007_messenger.sql:13-34", "supabase/migrations/202612100007_messenger.sql:151-159"],
  });

  const studentHistory = await expectRejected("student family history", "42501", () =>
    as(ids.studentA, tx => tx.query("select public.messenger('history', $1::jsonb)", [JSON.stringify({ room: familyRoom })]))
  );
  record({
    id: "student-excluded-from-family-room",
    description: "The linked student is not a participant in the parent-teacher family room and is denied access.",
    actor: "Student Aarav Kulkarni (Family A)",
    expected: "history rejected with 42501",
    actual: `rejected=${studentHistory.rejected} code=${studentHistory.code}`,
    status: studentHistory.rejected && studentHistory.code === "42501" ? "pass" : "fail",
    sourceRefs: ["supabase/migrations/202612100007_messenger.sql:13-34", "docs/messenger.md:44"],
  });

  const signalsA = await as(ids.parentA, tx => tx.query("select room from public.messenger_signals where room=$1", [familyRoom]));
  const signalsB = await as(ids.parentB, tx => tx.query("select room from public.messenger_signals where room=$1", [familyRoom]));
  record({
    id: "realtime-signal-rls",
    description: "The opaque realtime signal row for the family room is visible only to room participants.",
    actor: "Parent Anaya vs Parent Rohan",
    expected: "linked parent 1 signal row; unrelated parent 0",
    actual: `linked=${signalsA.rows.length}; unrelated=${signalsB.rows.length}`,
    status: signalsA.rows.length === 1 && signalsB.rows.length === 0 ? "pass" : "fail",
    sourceRefs: [
      "supabase/migrations/202612100007_messenger.sql:70-81 (messenger_signals RLS)",
      "docs/messenger.md:40",
    ],
  });

  await db.close();

  const failed = checks.filter(c => c.status === "fail");
  const result = {
    generatedAt: new Date().toISOString(),
    project: "Jai Hind Learning",
    revision: "978ac2d22526cdfe0e9733b9484388b773f4ca3b",
    revisionShort: "978ac2d",
    environment: {
      database: "PGlite in-memory PostgreSQL (WASM), offline",
      migrationsApplied: MIGRATIONS,
      network: "none",
      credentials: "none",
      portfolioPreparationAdditions: ["verification/privacy-check.ts"],
    },
    syntheticData: {
      school: "Godavari Valley Demo School (synthetic)",
      classroom: "Class 8-A (synthetic)",
      targetRecord: { id: target.id, student: "Aarav Kulkarni", parent: "Anaya Kulkarni", date: ATTENDANCE_DATE, statusOriginal: "absent", statusAfterReasonedCorrection: "late" },
      unrelatedFamily: { student: "Sana Pawar", parent: "Rohan Pawar" },
      familyRoom: { id: familyRoom, messageId, body: MESSAGE_BODY },
    },
    summary: { total: checks.length, passed: checks.length - failed.length, failed: failed.length, verdict: failed.length === 0 ? "PASS" : "FAIL" },
    checks,
  };
  await writeFile(outputPath, JSON.stringify(result, null, 2), "utf8");
  console.log(`\nSummary: ${result.summary.passed}/${result.summary.total} checks passed. Result written to ${outputPath}`);
  if (failed.length > 0) process.exitCode = 1;
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
