// Выполняет SQL-файлы в локальный Postgres. По умолчанию — «чистый» Postgres
// на 5433 (см. scripts/setup-db-local.ps1); при заданном DATABASE_URL —
// соединение из переменной (например, docker-стек Supabase на 54322:
// postgresql://postgres:postgres@127.0.0.1:54322/postgres).
// Перед выполнением убеждается, что база существует (создаёт при
// необходимости; для DATABASE_URL база должна существовать).
// Использование: node run-sql.js file1.sql [file2.sql ...]
// Останавливается на первой ошибке, печатает NOTICE.
const { Client } = require('pg');
const fs = require('fs');

function connection(database) {
  if (process.env.DATABASE_URL) {
    return { connectionString: process.env.DATABASE_URL };
  }
  return {
    host: 'localhost',
    port: 5433,
    user: 'postgres',
    database,
  };
}

async function connect(database) {
  const client = new Client(connection(database));
  await client.connect();
  client.on('notice', (n) => console.log('NOTICE:', n.message));
  return client;
}

async function main() {
  const files = process.argv.slice(2);
  if (files.length === 0) {
    console.error('no sql files given');
    process.exit(2);
  }

  // База должна существовать (для DATABASE_URL — заведена заранее)
  if (!process.env.DATABASE_URL) {
    const bootstrap = await connect('postgres');
    const exists = await bootstrap.query(
      "select 1 from pg_database where datname = 'casenest'",
    );
    if (exists.rowCount === 0) {
      console.log('creating database casenest');
      await bootstrap.query('create database casenest');
    }
    await bootstrap.end();
  }

  const client = await connect('casenest');
  for (const file of files) {
    const sql = fs.readFileSync(file, 'utf8');
    try {
      const result = await client.query(sql);
      // Sмоук-файлы завершаются итоговым SELECT, но node-pg для
      // multi-statement запросов не возвращает rows/fields — итог печатается
      // NOTICE'ами внутри самих файлов. Печатаем строки для одиночных SELECT.
      if (Array.isArray(result.rows) && result.rows.length > 0) {
        for (const row of result.rows) {
          console.log('ROW:', JSON.stringify(row));
        }
      }
      console.log('OK:', file);
    } catch (err) {
      console.error('FAILED:', file, '\n', err.message);
      process.exit(1);
    }
  }
  await client.end();
  console.log('ALL DONE');
}

main().catch((err) => {
  console.error('FATAL:', err.message);
  process.exit(1);
});
