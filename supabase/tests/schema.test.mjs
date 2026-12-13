// Database tests: apply every migration to an in-memory Postgres (PGlite) with
// stand-ins for what Supabase provides (auth.users, auth.uid(), anon and
// authenticated roles), then check triggers, RLS, functions and views.
// Run: cd supabase/tests && npm install && npm test

import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const dir = process.argv[2] ?? new URL('../migrations', import.meta.url).pathname;
const db = new PGlite({ extensions: { pgcrypto } });

// Minimal stand-in for what Supabase provides before migrations run.
await db.exec(`
  create role anon nologin; create role authenticated nologin; create role service_role nologin;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated;
  grant usage on schema public to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant all on functions to anon, authenticated;
`);

for (const f of readdirSync(dir).filter(f => f.endsWith('.sql')).sort()) {
  await db.exec(readFileSync(join(dir, f), 'utf8'));
  console.log('applied', f);
}

const A = '00000000-0000-0000-0000-00000000000a';
const B = '00000000-0000-0000-0000-00000000000b';
await db.exec(`insert into auth.users (id, email) values ('${A}', 'a@x.test'), ('${B}', 'b@x.test');`);

let pass = 0, fail = 0;
const ok = (cond, msg) => { cond ? pass++ : fail++; console.log((cond ? 'PASS ' : 'FAIL ') + msg); };
const as = async (u, role = 'authenticated') => {
  await db.exec(`reset role;`);
  await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [u ?? '']);
  await db.exec(`set role ${role};`);
};
// PGlite's clock can return the same time for two quick statements; checks
// that one change is later than another wait a moment first.
const tick = () => new Promise(r => setTimeout(r, 5));
const q = async (sql, p) => (await db.query(sql, p)).rows;
const throws = async (sql, p, re) => {
  try { await db.query(sql, p); return false; }
  catch (e) { return re ? re.test(e.message) : true; }
};

await as(A);
const APP = '11111111-1111-1111-1111-111111111111';
const [{ log_application: id }] = await q(
  `select log_application(p_company_name => 'Stripe', p_role_title => ' iOS Engineer ',
     p_applied_at => '2026-12-01T17:00:00Z', p_salary_min => 150000, p_salary_max => 180000, p_id => $1)`, [APP]);
ok(id === APP, 'log_application returns the given id');
let [app] = await q(`select * from application where id = $1`, [APP]);
ok(app.status === 'applied', `status is applied (${app.status})`);
ok(app.role_title === 'iOS Engineer', 'role title trimmed');
ok(app.salary_period === 'year', 'salary_period defaults to year');
ok(String(app.applied_on).includes('2026') , `applied_on set (${app.applied_on})`);

await q(`select log_application('Stripe', 'iOS Engineer', p_id => $1)`, [APP]);
ok((await q(`select count(*)::int n from application`))[0].n === 1, 'retry with same id does not duplicate');
await q(`select log_application('  stripe ', 'Backend Engineer')`);
ok((await q(`select count(*)::int n from company`))[0].n === 1, 'company reused case-insensitively');
ok((await q(`select count(*)::int n from event where kind = 'applied'`))[0].n === 2, 'applied events created');

ok(await throws(`insert into offer (application_id, base) values ($1, 200000)`, [APP], /no offer_received/),
   'offer rejected without offer_received event');
const [{ id: EV }] = await q(`insert into event (application_id, kind, actor) values ($1, 'offer_received', 'company') returning id`, [APP]);
ok(!(await throws(`insert into offer (application_id, base) values ($1, 200000)`, [APP])), 'offer accepted after event');
ok((await q(`select status from application where id = $1`, [APP]))[0].status === 'offer', 'status is offer');

await q(`update event set deleted_at = now() where id = $1`, [EV]);
ok((await q(`select count(*)::int n from offer where deleted_at is null`))[0].n === 0, 'offer retired when event soft-deleted');
ok((await q(`select status from application where id = $1`, [APP]))[0].status === 'applied', 'status back to applied');

await q(`insert into event (application_id, kind, actor) values ($1, 'offer_received', 'company')`, [APP]);
ok(!(await throws(`insert into offer (application_id, base) values ($1, 210000)`, [APP])), 'new offer allowed after old one retired');
await q(`insert into event (application_id, kind) values ($1, 'offer_accepted')`, [APP]);
ok((await q(`select status from application where id = $1`, [APP]))[0].status === 'accepted', 'status accepted from event');

ok(await throws(`select recompute_application_status($1)`, [APP], /permission denied/), 'recompute not callable by users');

ok((await q(`select count(*)::int n from funnel_links`))[0].n > 0, 'funnel_links view works');
ok((await q(`select total_applied from dashboard_stats`))[0].total_applied == 2, 'dashboard_stats works');

// Views the iOS app reads
const [ov] = await q(`select * from application_overview where id = $1`, [APP]);
for (const col of ['salary_min', 'salary_max', 'salary_period', 'work_mode', 'location', 'job_url', 'notes', 'created_at']) {
  ok(col in ov, `application_overview has ${col}`);
}
const OLD = '22222222-2222-2222-2222-222222222222';
await q(`select log_application('Hooli', 'Engineer', p_applied_at => now() - interval '30 days', p_id => $1)`, [OLD]);
ok((await q(`select display_status from application_overview where id = $1`, [OLD]))[0].display_status === 'ghosted',
   'silent application older than ghost_after_days shows as ghosted');
ok((await q(`select status from application where id = $1`, [OLD]))[0].status === 'applied',
   'ghosted is display-only; stored status stays applied');
const links = await q(`select source, target, value from funnel_links`);
const applied = (await q(`select count(*)::int n from application_overview where applied_at is not null`))[0].n;
ok(links.filter(l => l.source === 'Applied').reduce((s, l) => s + l.value, 0) === applied,
   'funnel: every applied application leaves the Applied node');
const inflow = n => links.filter(l => l.target === n).reduce((s, l) => s + l.value, 0);
const outflow = n => links.filter(l => l.source === n).reduce((s, l) => s + l.value, 0);
for (const mid of ['Responded', 'Interviewed', 'Offer']) {
  if (inflow(mid) > 0) ok(inflow(mid) === outflow(mid), `funnel: ${mid} flow in equals flow out`);
}

// update_application: edit an application after logging it
const EDIT = '33333333-3333-3333-3333-333333333333';
await q(`select log_application('Initech', 'Engineer', p_applied_at => '2026-11-01T15:00:00Z',
           p_location => 'Austin', p_notes => 'old note', p_id => $1)`, [EDIT]);
await q(`select update_application($1, ' Globex ', ' Senior Engineer ', '2026-10-28T15:00:00Z',
           p_level => 'Senior', p_salary_min => 120000, p_salary_period => 'month', p_work_mode => 'remote')`, [EDIT]);
const [ed] = await q(`select * from application_overview where id = $1`, [EDIT]);
ok(ed.company_name === 'Globex' && ed.role_title === 'Senior Engineer', 'update_application changes company and title (trimmed)');
ok(ed.level === 'Senior' && ed.salary_min === 120000 && ed.salary_period === 'month' && ed.work_mode === 'remote',
   'update_application sets new details');
ok(ed.location === null && ed.notes === null, 'update_application clears fields left out');
ok(new Date(ed.applied_at).toISOString() === '2026-10-28T15:00:00.000Z', 'update_application moves the applied date');
ok((await q(`select applied_on::text d from application where id = $1`, [EDIT]))[0].d === '2026-10-28',
   'applied_on follows the moved applied event');
ok((await q(`select count(*)::int n from event where application_id = $1 and kind = 'applied'`, [EDIT]))[0].n === 1,
   'update_application does not add a second applied event');
ok((await q(`select count(*)::int n from company where lower(name) = 'initech'`))[0].n === 1,
   'old company is kept');
await q(`select update_application($1, 'globex', 'Senior Engineer', '2026-10-28T15:00:00Z')`, [EDIT]);
ok((await q(`select count(*)::int n from company where lower(name) = 'globex'`))[0].n === 1,
   'update_application reuses an existing company case-insensitively');

await q(`insert into event (application_id, kind, actor, occurred_at) values ($1, 'response', 'company', '2026-11-05T15:00:00Z')`, [EDIT]);
ok(await throws(`select update_application($1, 'Globex', 'Senior Engineer', '2026-11-10T15:00:00Z')`, [EDIT], /first update on the timeline/),
   'applied date cannot move past a later timeline step');
ok((await q(`select status from application where id = $1`, [EDIT]))[0].status === 'screening',
   'status unchanged after the rejected edit');

// application_sync: the delta-sync feed for the iOS cache
const syncRow = async id => (await q(`select * from application_sync where id = $1`, [id]))[0];
let s0 = await syncRow(EDIT);
ok(s0 && s0.company_name === 'Globex' && s0.status === 'screening' && s0.deleted_at === null,
   'application_sync has the live application');
ok(new Date(s0.applied_at).toISOString() === '2026-10-28T15:00:00.000Z' && s0.first_response_at !== null,
   'application_sync derives applied and first-response times');
ok(s0.ghost_after_days === 21, 'application_sync carries the ghosting threshold');
ok(new Date(s0.sync_updated_at) >= new Date((await q(`select updated_at from application where id = $1`, [EDIT]))[0].updated_at),
   'sync_updated_at is at least the application updated_at');

await tick();
await q(`insert into event (application_id, kind, actor, note) values ($1, 'note', 'me', 'called them')`, [EDIT]);
let s1 = await syncRow(EDIT);
ok(new Date(s1.sync_updated_at) > new Date(s0.sync_updated_at), 'adding a note moves sync_updated_at');
ok(new Date(s1.last_event_at) > new Date(s0.last_event_at), 'adding a note moves last_event_at');

await tick();
await q(`update company set name = 'Globex Corp' where lower(name) = 'globex'`);
let s2 = await syncRow(EDIT);
ok(s2.company_name === 'Globex Corp' && new Date(s2.sync_updated_at) > new Date(s1.sync_updated_at),
   'renaming the company moves sync_updated_at');

const [{ id: NOTE }] = await q(`select id from event where application_id = $1 and kind = 'note'`, [EDIT]);
await tick();
await q(`update event set deleted_at = now() where id = $1`, [NOTE]);
let s3 = await syncRow(EDIT);
ok(new Date(s3.sync_updated_at) > new Date(s2.sync_updated_at), 'deleting an event moves sync_updated_at');

const GONE = '44444444-4444-4444-4444-444444444444';
await q(`select log_application('Hooli', 'Engineer', p_id => $1)`, [GONE]);
await q(`update application set deleted_at = now() where id = $1`, [GONE]);
const gone = await syncRow(GONE);
ok(gone && gone.deleted_at !== null, 'application_sync keeps soft-deleted applications with deleted_at');
ok((await q(`select count(*)::int n from application_overview where id = $1`, [GONE]))[0].n === 0,
   'application_overview still hides them');

const cursor = s3.sync_updated_at;
const changed = await q(`select id from application_sync where sync_updated_at >= $1`, [cursor]);
ok(changed.some(r => r.id === GONE) && changed.some(r => r.id === EDIT) && !changed.some(r => r.id === APP),
   'filtering on the cursor returns only rows changed since');

// Interview writes: schedule_round, update_event, delete_event
const IV = '55555555-5555-5555-5555-555555555555';
await q(`select log_application('Umbrella', 'Engineer', p_applied_at => '2026-11-01T15:00:00Z', p_id => $1)`, [IV]);
const roundsOf = async id => q(`select id, sequence, type, scheduled_at, deleted_at from round
                                  where application_id = $1 order by sequence, created_at`, [id]);
const statusOf = async id => (await q(`select status from application where id = $1`, [id]))[0].status;

const [{ schedule_round: R1EV }] = await q(
  `select schedule_round($1, 'recruiter_screen', '2026-11-05T15:00:00Z')`, [IV]);
let [ev1] = await q(`select * from event where id = $1`, [R1EV]);
let rounds = await roundsOf(IV);
ok(rounds.length === 1 && rounds[0].sequence === 1 && ev1.round_id === rounds[0].id && ev1.kind === 'round_scheduled',
   'schedule_round adds round 1 and its event together');
ok(await statusOf(IV) === 'screening', 'a recruiter screen makes the status screening');

const [{ schedule_round: R2EV }] = await q(`select schedule_round($1, 'technical', '2026-11-10T15:00:00Z')`, [IV]);
ok((await roundsOf(IV)).map(r => r.sequence).join() === '1,2', 'schedule_round numbers the next round 2');
ok(await statusOf(IV) === 'interviewing', 'a technical round makes the status interviewing');

ok(await throws(`select schedule_round($1, 'not_a_type', now())`, [IV], /check/),
   'schedule_round rejects an unknown type');
ok((await roundsOf(IV)).length === 2 && (await q(`select count(*)::int n from event where application_id = $1`, [IV]))[0].n === 3,
   'a failed schedule_round leaves no round and no event behind');

await q(`select update_event($1, '2026-11-12T15:00:00Z', 'onsite')`, [R2EV]);
let [r2] = (await roundsOf(IV)).filter(r => r.sequence === 2);
let [ev2] = await q(`select occurred_at from event where id = $1`, [R2EV]);
ok(r2.type === 'onsite' && new Date(r2.scheduled_at).toISOString() === '2026-11-12T15:00:00.000Z'
   && new Date(ev2.occurred_at).toISOString() === '2026-11-12T15:00:00.000Z',
   'update_event moves the event and its round, and changes the type');
await q(`select update_event($1, '2026-11-12T15:00:00Z')`, [R2EV]);
ok((await roundsOf(IV)).find(r => r.sequence === 2).type === 'onsite', 'update_event without a type keeps it');

await q(`select update_event($1, '2026-11-12T15:00:00Z', 'recruiter_screen')`, [R2EV]);
ok(await statusOf(IV) === 'screening', 'update_event recomputes the status with the new type');
await q(`select update_event($1, '2026-11-12T15:00:00Z', 'technical')`, [R2EV]);

const [{ id: APPLIED_IV }] = await q(`select id from event where application_id = $1 and kind = 'applied'`, [IV]);
ok(await throws(`select delete_event($1)`, [APPLIED_IV], /applied step/), 'delete_event refuses the applied step');

await q(`select delete_event($1)`, [R1EV]);
rounds = await roundsOf(IV);
ok((await q(`select deleted_at from event where id = $1`, [R1EV]))[0].deleted_at !== null
   && rounds.find(r => r.sequence === 1).deleted_at !== null,
   'delete_event removes the event and its round together');
ok(await throws(`select delete_event($1)`, [R1EV], /not found/), 'a deleted event reads as not found');

await q(`select schedule_round($1, 'final', '2026-11-20T15:00:00Z')`, [IV]);
ok((await roundsOf(IV)).filter(r => r.deleted_at === null).map(r => r.sequence).join() === '2,3',
   'after a delete, the next round follows the highest live one');

// Cross-user references
await as(B);
ok(await throws(`select schedule_round($1, 'technical', now())`, [IV], /not found/),
   'another user cannot schedule a round on the application');
ok(await throws(`select update_event($1, now())`, [R2EV], /not found/), 'another user cannot move the event');
ok(await throws(`select delete_event($1)`, [R2EV], /not found/), 'another user cannot delete the event');
ok((await q(`select count(*)::int n from application_sync`))[0].n === 0, 'B cannot see A rows in application_sync');
ok(await throws(`select update_application($1, 'Mine', 'Mine', now())`, [EDIT], /not found/),
   'another user cannot edit the application');
const [{ id: DOC_B }] = await q(`insert into document (label) values ('B resume') returning id`);
const [{ id: CONTACT_B }] = await q(`insert into contact (name) values ('B contact') returning id`);
const [{ id: COMPANY_B }] = await q(`insert into company (name) values ('B Co') returning id`);
ok((await q(`select count(*)::int n from application`))[0].n === 0, 'B cannot see A applications');
await as(A);
ok(await throws(`update application set resume_id = $1 where id = $2`, [DOC_B, APP], /does not belong/), 'cannot attach another user\'s resume');
ok(await throws(`insert into application_contact (application_id, contact_id) values ($1, $2)`, [APP, CONTACT_B], /does not belong/), 'cannot link another user\'s contact');
ok(await throws(`insert into contact (name, company_id) values ('x', $1)`, [COMPANY_B], /does not belong/), 'contact cannot point at another user\'s company');

await as(null, 'anon');
ok(await throws(`select log_application('X', 'Y')`, [], /permission denied/), 'anon cannot call log_application');
ok(await throws(`select update_application($1, 'X', 'Y', now())`, [EDIT], /permission denied/), 'anon cannot call update_application');
ok(await throws(`select * from application_sync`, [], /permission denied/), 'anon cannot read application_sync');
ok(await throws(`select schedule_round($1, 'technical', now())`, [IV], /permission denied/), 'anon cannot call schedule_round');
ok(await throws(`select update_event($1, now())`, [R2EV], /permission denied/), 'anon cannot call update_event');
ok(await throws(`select delete_event($1)`, [R2EV], /permission denied/), 'anon cannot call delete_event');

ok(await throws(`select delete_account()`, [], /permission denied/), 'anon cannot call delete_account');

// Deleting an account removes everything the user owns, and nothing of anyone else's.
const owned = async (u) => {
  await db.exec(`reset role;`);
  const tables = ['profile', 'company', 'document', 'application', 'round', 'event', 'offer',
                  'contact', 'application_contact'];
  let n = 0;
  for (const t of tables) n += (await q(`select count(*)::int n from ${t} where user_id = $1`, [u]))[0].n;
  return n + (await q(`select count(*)::int n from auth.users where id = $1`, [u]))[0].n;
};
const bBefore = await owned(B);
ok((await owned(A)) > 1, 'A owns rows before deleting the account');
await as(A);
await q(`select delete_account()`);
ok((await owned(A)) === 0, 'delete_account removes the user and every row they own');
ok((await owned(B)) === bBefore && bBefore > 1, 'delete_account leaves other users alone');

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
