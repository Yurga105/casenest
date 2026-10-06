// Проверяет, применена ли схема (существование таблицы public.clients).
// Код возврата 0 — применена, 1 — нет. База/сервер должны быть запущены.
const { Client } = require('pg');

async function main() {
  const client = new Client({
    host: 'localhost',
    port: 5433,
    user: 'postgres',
    database: 'casenest',
  });
  try {
    await client.connect();
    const res = await client.query(
      "select 1 from information_schema.tables " +
      "where table_schema = 'public' and table_name = 'clients'",
    );
    if (res.rowCount === 0) {
      console.log('schema not applied');
      process.exit(1);
    }
    console.log('schema applied');
    process.exit(0);
  } catch (err) {
    // базы casenest может не быть — это тоже «не применена»
    console.log('schema not applied (' + err.message.split('\n')[0] + ')');
    process.exit(1);
  } finally {
    try { await client.end(); } catch (_) {}
  }
}

main();
