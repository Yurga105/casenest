// Выполняет SQL-файлы в локальном Postgres. По умолчанию — docker-стек
// Supabase (deploy/docker-compose.yml) на 54322:
// postgresql://postgres:postgres@127.0.0.1:54322/postgres.
// При заданном DATABASE_URL — соединение из переменной (база должна существовать).
// Использование: node run-sql.js file1.sql [file2.sql ...]
// Останавливается на первой ошибке, печатает NOTICE.
const { Client } = require('pg');
const fs = require('fs');

const DEFAULT_DB = 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';

function connection() {
  return { connectionString: process.env.DATABASE_URL || DEFAULT_DB };
}

async function connect() {
  const client = new Client(connection());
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

  const client = await connect();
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
