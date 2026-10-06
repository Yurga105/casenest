// Удаляет базу casenest (для -Reset в setup-db-local.ps1).
const { Client } = require('pg');

async function main() {
  const client = new Client({
    host: 'localhost',
    port: 5433,
    user: 'postgres',
    database: 'postgres',
  });
  await client.connect();
  await client.query(
    "select pg_terminate_backend(pid) from pg_stat_activity " +
    "where datname = 'casenest' and pid <> pg_backend_pid()",
  );
  await client.query('drop database if exists casenest');
  await client.end();
  console.log('database casenest dropped');
}

main().catch((err) => {
  console.error('FATAL:', err.message);
  process.exit(1);
});
