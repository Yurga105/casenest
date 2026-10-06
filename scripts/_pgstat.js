// Диагностика: активные запросы и блокировки в БД casenest.
const { Client } = require('pg');

async function main() {
  const client = new Client({
    host: 'localhost',
    port: 5433,
    user: 'postgres',
    database: 'casenest',
  });
  await client.connect();
  const r = await client.query(
    "select pid, state, wait_event_type, wait_event, " +
    "now() - xact_start as xact_age, left(query, 90) as q " +
    "from pg_stat_activity where datname = 'casenest'",
  );
  console.log(JSON.stringify(r.rows, null, 1));
  await client.end();
}

main().catch((err) => {
  console.error('FATAL:', err.message);
  process.exit(1);
});
