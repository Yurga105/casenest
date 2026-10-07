// Проверка RBAC-модели (ADR-0004) и computed relationship профиля.
// Использование:
//   node _rbaccheck.js                       — zonky-Postgres на 5433
//   $env:DATABASE_URL='...54322/postgres'; node _rbaccheck.js
// Печатает: наличие функции profile, список политик контента,
// участников Лютика. Код выхода 1, если что-то не так.
const { Client } = require('pg');

const EXPECTED_POLICIES = {
  artifacts: ['delete_tester', 'insert_tester', 'update_tester'],
  steps: ['delete_tester', 'insert_tester', 'update_tester'],
  checklist_items: ['delete_tester', 'insert_tester', 'update_tester'],
  tags: ['delete_admin', 'insert_admin', 'update_admin'],
  artifact_tags: ['delete_tester', 'insert_tester', 'update_tester'],
};

async function main() {
  const client = new Client(
    process.env.DATABASE_URL
      ? { connectionString: process.env.DATABASE_URL }
      : { host: 'localhost', port: 5433, user: 'postgres', database: 'casenest' },
  );
  await client.connect();
  let fail = 0;
  const check = (name, ok, extra = '') => {
    console.log(`${ok ? 'OK  ' : 'FAIL'} ${name}${extra ? ` — ${extra}` : ''}`);
    if (!ok) fail++;
  };

  const fn = await client.query(
    `select count(*)::int as n from pg_proc p
       join pg_namespace ns on ns.oid = p.pronamespace
      where ns.nspname = 'public' and p.proname = 'profile'`,
  );
  check('function public.profile(client_members) exists', fn.rows[0].n === 1);

  const pol = await client.query(
    `select c.relname as tablename, pol.polname as policy_name
       from pg_policy pol
       join pg_class c on c.oid = pol.polrelid
       join pg_namespace ns on ns.oid = c.relnamespace
      where ns.nspname = 'public'
        and c.relname in ('artifacts','steps','checklist_items','tags','artifact_tags')
      order by c.relname, pol.polname`,
  );
  const actual = {};
  for (const r of pol.rows) {
    const m = r.policy_name.match(/_(insert|update|delete)_([a-z]+)$/);
    if (m) (actual[r.tablename] ??= []).push(`${m[1]}_${m[2]}`);
  }
  for (const [table, expected] of Object.entries(EXPECTED_POLICIES)) {
    const got = (actual[table] ?? []).sort();
    check(
      `policies ${table}`,
      JSON.stringify(got) === JSON.stringify([...expected].sort()),
      `got: ${got.join(', ')}`,
    );
  }

  const luytik = await client.query(
    `select role from public.client_members
      where client_id = 'b0000000-0000-0000-0000-000000000002' order by role`,
  );
  check(
    'Лютик has admin+tester',
    JSON.stringify(luytik.rows.map((r) => r.role)) ===
      JSON.stringify(['admin', 'tester']),
    luytik.rows.map((r) => r.role).join(', '),
  );

  const embed = await client.query(
    `select m.role, p.email from public.client_members m
       cross join lateral public.profile(m) p
      where m.client_id = 'b0000000-0000-0000-0000-000000000002'
      order by p.email`,
  );
  check(
    'computed relationship resolves emails',
    embed.rows.length === 2 && embed.rows.every((r) => r.email),
    embed.rows.map((r) => r.email).join(', '),
  );

  await client.end();
  process.exit(fail === 0 ? 0 : 1);
}

main().catch((e) => {
  console.error('ERR:', e.message);
  process.exit(1);
});
