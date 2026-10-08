// Прогон RLS-смоук-тестов (supabase/tests/rls_smoke_test_*.sql) через pg
// против локальной БД (порт 54322, postgres/postgres) — замена psql.
// Каждый файл отправляется одним multi-statement запросом (simple protocol);
// итог тестов приходит NOTICE'ом «SUMMARY: N / M passed - ALL GREEN».
//
// Запуск: node scripts/run_rls_tests.js [номер]   // например: 2 → только _2
const fs = require('fs');
const path = require('path');
const { Client } = require('pg');

const DB = 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';

const only = process.argv[2];
const dir = path.join(__dirname, '..', 'supabase', 'tests');
const files = fs
  .readdirSync(dir)
  .filter((f) => /^rls_smoke_test_\d+\.sql$/.test(f))
  .filter((f) => !only || f.includes(`_${only}.`))
  .sort();

(async () => {
  if (files.length === 0) {
    console.error('не найдено файлов rls_smoke_test_*.sql');
    process.exit(1);
  }
  let failed = false;
  for (const f of files) {
    const sql = fs.readFileSync(path.join(dir, f), 'utf8');
    const client = new Client({ connectionString: DB });
    const notices = [];
    client.on('notice', (n) => notices.push(`[${n.severity}] ${n.message}`));
    await client.connect();
    try {
      await client.query(sql);
    } catch (e) {
      failed = true;
      console.error(`${f}: SQL ERROR: ${String(e.message).slice(0, 300)}`);
    } finally {
      await client.end();
    }
    const summary = notices.filter((s) => s.includes('SUMMARY'));
    console.log(`${f}:`);
    for (const n of notices) {
      if (n.includes('FAIL') || n.includes('SUMMARY')) console.log('  ' + n);
    }
    if (summary.length === 0) {
      console.log('  [WARNING] SUMMARY-notice не получен');
      failed = true;
    } else if (summary.some((s) => !s.includes('ALL GREEN'))) {
      failed = true;
    }
  }
  console.log(failed ? '\nRLS TESTS: FAILED' : '\nRLS TESTS: ALL GREEN');
  process.exit(failed ? 1 : 0);
})().catch((e) => {
  console.error('RUNNER FATAL:', e.message);
  process.exit(1);
});
