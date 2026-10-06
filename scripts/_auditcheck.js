// Диагностика: содержимое audit_log + повтор расчёта из smoke2 под admin.
const { Client } = require('pg');

async function main() {
  const client = new Client({
    host: 'localhost',
    port: 5433,
    user: 'postgres',
    database: 'casenest',
  });
  await client.connect();

  const all = await client.query(
    'select id, client_id, user_id, table_name, action, changed_data ' +
    'from public.audit_log order by id desc limit 8',
  );
  console.log('--- last audit rows (as postgres) ---');
  for (const r of all.rows) {
    console.log(JSON.stringify(r));
  }

  await client.query(
    "select set_config('request.jwt.claim.sub', " +
    "'a1000000-0000-0000-0000-000000000001', false)," +
    " set_config('role', 'authenticated', false)",
  );
  const cnt = await client.query(
    "select count(*)::int as n from public.audit_log " +
    "where table_name = 'artifacts' and action = 'update' " +
    "and changed_data -> 'new' ->> 'title' = 'Artefakt testera v2'",
  );
  console.log('--- admin view count: ' + cnt.rows[0].n + ' ---');

  await client.end();
}

main().catch((err) => {
  console.error('FATAL:', err.message);
  process.exit(1);
});
