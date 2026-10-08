// UI e2e-проверки для роли tester (ADR-0004, ревизии 2026-10-07/08).
// Повторяет ключевые пункты docs/e2e-checklist.md §3-4 в headless Edge:
//   - логин tester@casenest.local;
//   - создание модуля (структура — теперь и tester);
//   - создание тест-кейса и НЕМЕДЛЕННАЯ видимость его в списке модуля
//     (регресс stale-провайдера artifactsProvider);
//   - добавление шага в кейс (регресс бэклога 010: удаление кейса
//     с шагами идёт через FK-каскад и раньше ломало аудит);
//   - удаление кейса и исчезновение из списка;
//   - у tester НЕТ кнопки «Создать клиента» (клиентский цикл — admin);
//   - смена клиента сбрасывает URL на '/' (регресс stale-URL);
//   - ни одного исключения в консоли браузера.
//
// Требования: локальный supabase (db reset), flutter dev-сервер на
// 127.0.0.1:8080 (flutter run -d web-server --web-port 8080),
// puppeteer-core в scripts/node_modules (npm i --prefix scripts puppeteer-core).
//
// Запуск: node scripts/ui_e2e_tester.js
const puppeteer = require('puppeteer-core');

// BASE_URL / E2E_EMAIL / E2E_PASSWORD / E2E_BROWSER — оверрайды (прогон против
//   deploy-стенда: BASE_URL=http://127.0.0.1:8088 node scripts/ui_e2e_tester.js).
//   E2E_BROWSER — путь к Chromium-браузеру (Edge/Chrome/Chromium). Дефолт — Edge;
//   отдельные сборки Edge умирают при headless-запуске под puppeteer с Code: 0
//   (замечено на 154.0.4258.62) — тогда прогоняем через Chrome:
//   E2E_BROWSER="C:\Program Files\Google\Chrome\Application\chrome.exe" node ...
const BASE = process.env.BASE_URL || 'http://127.0.0.1:8080';
const EMAIL = process.env.E2E_EMAIL || 'tester@casenest.local';
const PASSWORD = process.env.E2E_PASSWORD || 'casenest123';
const EDGE = process.env.E2E_BROWSER ||
  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const TS = Date.now().toString().slice(-6); // уникальность имён между прогонами
const MODULE = `M e2e ${TS}`;
const CASE = `TC e2e ${TS}`;

let failures = 0;
let failPage = null; // для посмертной диагностики в catch
function ok(cond, name) {
  console.log(`${cond ? 'PASS' : 'FAIL'}: ${name}`);
  if (!cond) failures++;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Текущий маршрут go_router живёт в location.hash ('#/m/xxx'); на корне
// hash пуст или '#/'. В browser-контекст (waitForFunction/evaluate) нельзя
// ссылаться на локальные функции — только инлайн-выражения.
const hashRoute = () => (location.hash || '').replace(/^#/, '') || '/';

// Ожидание semantics-узла по тексту/aria-label. Flutter web (CanvasKit)
// не кладёт текст в DOM, пока не включено дерево доступности; кнопки
// хранят текст в textContent листовых flt-semantics, tooltip'ы и поля
// ввода — в aria-label.
// ВАЖНО: у flt-semantics aria-label — СОБСТВЕННАЯ метка узла (например,
// ListTile с PopupMenuButton: aria-label = имя модуля), а textContent —
// АГРЕГАТ всех потомков («РомашкаИнтернет-магазин…»). Поэтому листовой
// фильтр применяем только к поиску по textContent.
// exact: совпадение целиком; last: последний из совпавших (overlay-меню
// и диалоги в DOM идут после основного дерева).
async function waitForLabel(page, text, { timeout = 10000, exact = false, last = false } = {}) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const handle = await page.evaluateHandle(
      (t, isExact, isLast) => {
        const isLeaf = (n) =>
          ![...n.children].some((c) => c.tagName === 'FLT-SEMANTICS');
        const match = (hay) =>
          hay.length > 0 && (isExact ? hay === t : hay.includes(t));
        const nodes = [
          ...document.querySelectorAll('flt-semantics, [aria-label]'),
        ].filter((n) => {
          if (n.tagName === 'FLT-SEMANTICS') {
            const aria = (n.getAttribute('aria-label') || '').trim();
            if (aria) return match(aria); // собственная метка узла
            if (!isLeaf(n)) return false; // агрегат потомков — мимо
          }
          return match((n.getAttribute('aria-label') || n.textContent || '').trim());
        });
        return isLast ? nodes[nodes.length - 1] || null : nodes[0] || null;
      },
      text,
      exact,
      last,
    );
    const el = handle.asElement();
    if (el) return el;
    await sleep(300);
  }
  throw new Error(`timeout: «${text}»${exact ? ' (точно)' : ''} не найден в semantics`);
}

async function clickLabel(page, text, opts) {
  // Semantics-узлы Flutter web бывают нулевого размера или перестраиваются
  // между поиском и кликом — кликаем центром bbox с повторами.
  for (let attempt = 0; attempt < 3; attempt++) {
    const el = await waitForLabel(page, text, { ...opts, timeout: 3000 });
    const box = await el.boundingBox();
    if (box) {
      await page.mouse.click(
        box.x + box.width / 2,
        box.y + box.height / 2,
      );
      await sleep(400); // дождаться анимации/маршрута
      return;
    }
    await sleep(300);
  }
  throw new Error(`не удаётся кликнуть «${text}»: пустой boundingBox`);
}

async function typeInto(page, labelText, value) {
  for (let attempt = 0; attempt < 3; attempt++) {
    // Поля ввода — настоящие <input aria-label>; фокусируем напрямую.
    const input = await page.evaluateHandle(
      (t) =>
        [...document.querySelectorAll('input[aria-label]')].find((n) =>
          n.getAttribute('aria-label').includes(t),
        ) || null,
      labelText,
    );
    const el = input.asElement();
    if (el) {
      await el.focus();
      await sleep(200);
      await page.keyboard.type(value, { delay: 20 });
      return;
    }
    await sleep(300);
  }
  throw new Error(`не удаётся ввести текст в «${labelText}»`);
}

async function main() {
  const browser = await puppeteer.launch({
    executablePath: EDGE,
    headless: 'new',
    args: ['--no-sandbox', '--window-size=1400,900'],
  });
  const page = await browser.newPage();
  failPage = page;
  await page.setViewport({ width: 1400, height: 900 });

  const consoleErrors = [];
  page.on('console', (m) => {
    if (m.type() === 'error') consoleErrors.push(m.text());
  });
  page.on('pageerror', (e) => consoleErrors.push(String(e)));

  await page.goto(BASE, { waitUntil: 'networkidle0', timeout: 60000 });

  // Включаем дерево доступности: скрытая кнопка-плейсхолдер Flutter web
  // невидима для обычного клика — активируем программно.
  await page.waitForSelector('flt-semantics-placeholder', { timeout: 20000 });
  await page.evaluate(() => {
    document.querySelector('flt-semantics-placeholder').click();
  });
  await page.waitForSelector('[aria-label]', { timeout: 20000 });

  // --- Логин ---
  await typeInto(page, 'Email', EMAIL);
  await typeInto(page, 'Пароль', PASSWORD);
  await clickLabel(page, 'Войти');
  // Ждём дерево проектов (значит, вошли и загрузились членства).
  await waitForLabel(page, 'Ромашка', { timeout: 20000 });
  ok(true, 'логин tester выполнен, дерево загрузилось');

  // --- Кнопка «Создать клиента» скрыта у tester ---
  const hasCreateClient = await page.evaluate(() =>
    [...document.querySelectorAll('[aria-label], flt-semantics')].some((n) =>
      (n.getAttribute('aria-label') || n.textContent || '').includes(
        'Создать клиента',
      ),
    ),
  );
  ok(!hasCreateClient, 'у tester нет кнопки «Создать клиента»');

  // --- Создание модуля (структура — теперь и tester) ---
  // Проекты клиента «Ромашка» — «Интернет-магазин» и «CRM»; раскрываем
  // первый (ExpansionTile), внутри — TextButton «Модуль».
  await clickLabel(page, 'Интернет-магазин'); // раскрыть проект в дереве
  await sleep(400);
  await clickLabel(page, 'Модуль', { last: true }); // TextButton в раскрытом проекте
  await typeInto(page, 'Название', MODULE);
  await clickLabel(page, 'Сохранить');
  await waitForLabel(page, MODULE, { timeout: 10000 });
  ok(true, `модуль «${MODULE}» создан и виден в дереве`);

  // --- Переход к списку артефактов модуля ---
  await clickLabel(page, MODULE);
  await page.waitForFunction(
    () => location.hash.startsWith('#/m/'),
    { timeout: 10000 },
  );
  await waitForLabel(page, 'Артефактов нет', { timeout: 10000 });
  ok(true, 'открыт пустой список артефактов модуля');

  // --- Создание тест-кейса ---
  await clickLabel(page, 'Создать'); // FAB
  await sleep(400);
  await typeInto(page, 'Название', CASE);
  await clickLabel(page, 'Создать', { last: true }); // кнопка диалога (FAB — первый в DOM)
  await page.waitForFunction(
    () => location.hash.startsWith('#/a/'),
    { timeout: 10000 },
  );
  ok(true, 'тест-кейс создан, открыта карточка');

  // --- Регресс бэклога 010: шаг в кейсе — удаление пойдёт через каскад ---
  // (раньше аудит шага не находил client_id по уже удалённому артефакту,
  // и весь DELETE откатывался)
  await clickLabel(page, 'Шаг', { exact: true });
  await waitForLabel(page, 'Действие', { timeout: 10000 });
  ok(true, 'в кейс добавлен шаг (удаление через каскад, регресс 010)');

  // --- Регресс stale-списка: возврат к списку — кейс сразу виден ---
  await clickLabel(page, MODULE); // через дерево (TreePanel не меняется)
  await page.waitForFunction(
    () => location.hash.startsWith('#/m/'),
    { timeout: 10000 },
  );
  await waitForLabel(page, CASE, { timeout: 10000 });
  ok(true, 'созданный кейс сразу виден в списке модуля (регресс stale)');

  // --- Удаление кейса ---
  await clickLabel(page, CASE); // открыть карточку
  await page.waitForFunction(
    () => location.hash.startsWith('#/a/'),
    { timeout: 10000 },
  );
  await clickLabel(page, 'Удалить артефакт');
  await clickLabel(page, 'Удалить', { exact: true }); // подтверждение диалога
  await page.waitForFunction(
    () => location.hash.startsWith('#/m/'),
    { timeout: 10000 },
  );
  await sleep(800); // список перезагружается
  const caseStillVisible = await page.evaluate(
    (t) =>
      [...document.querySelectorAll('[aria-label], flt-semantics')].some((n) =>
        (n.getAttribute('aria-label') || n.textContent || '').includes(t),
      ),
    CASE,
  );
  ok(!caseStillVisible, 'удалённый кейс исчез из списка');

  // --- Регресс stale-URL: смена клиента сбрасывает на стартовый экран ---
  const beforePath = await page.evaluate(hashRoute);
  await clickLabel(page, 'Ромашка'); // открыть выпадающий список клиентов
  await sleep(400);
  await clickLabel(page, 'Лютик'); // второй клиент Тима
  await sleep(600);
  const afterPath = await page.evaluate(hashRoute);
  ok(
    beforePath.startsWith('/m/') && afterPath === '/',
    `смена клиента сбросила URL: ${beforePath} → ${afterPath}`,
  );

  // --- Консоль без исключений ---
  const noise = consoleErrors.filter(
    (t) => !t.includes('net::') && !t.includes('favicon'),
  );
  ok(noise.length === 0, `нет ошибок консоли (${noise.length})`);
  for (const t of noise) console.log('  console.error:', t.slice(0, 200));

  await browser.close();
  console.log(
    failures === 0
      ? '\nE2E TESTER: ALL GREEN'
      : `\nE2E TESTER: ${failures} FAILED`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch(async (e) => {
  console.error('E2E FATAL:', e.message);
  if (failPage) {
    try {
      await failPage.screenshot({ path: '_e2e_fail.png' });
      const texts = await failPage.evaluate(() =>
        [...document.querySelectorAll('flt-semantics')]
          .map((n) => (n.textContent || '').trim().slice(0, 60))
          .filter(Boolean),
      );
      console.error('SEMANTICS AT FAIL:', JSON.stringify(texts, null, 1));
    } catch (_) {
      /* страница могла закрыться */
    }
  }
  process.exit(1);
});