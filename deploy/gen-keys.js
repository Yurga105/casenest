#!/usr/bin/env node
// Генерация секретов и JWT-ключей (anon / service_role) для deploy/.env.
// Без внешних зависимостей: HS256 через встроенный crypto.
//
// Использование:
//   node deploy/gen-keys.js > deploy/.env
// На сервере без node (из каталога deploy):
//   docker run --rm -v "${PWD}:/w" -w /w node:22-alpine node gen-keys.js > .env
const crypto = require('crypto');

const b64url = (x) =>
  Buffer.isBuffer(x) ? x.toString('base64url')
    : Buffer.from(JSON.stringify(x)).toString('base64url');

const sign = (secret, payload) => {
  const head = b64url({ alg: 'HS256', typ: 'JWT' });
  const body = b64url(payload);
  const sig = crypto
    .createHmac('sha256', secret)
    .update(`${head}.${body}`)
    .digest('base64url');
  return `${head}.${body}.${sig}`;
};

const rnd = (n) => crypto.randomBytes(n).toString('base64url');

const jwtSecret = rnd(48);
const postgresPassword = rnd(24);
const pgrstPassword = rnd(24);
const now = Math.floor(Date.now() / 1000);
const exp = now + 60 * 60 * 24 * 365 * 12; // ~12 лет
const base = { iss: 'casenest-stand', iat: now, exp };

const anonKey = sign(jwtSecret, { ...base, role: 'anon' });
const serviceKey = sign(jwtSecret, { ...base, role: 'service_role' });

console.log(`# Сгенерировано gen-keys.js ${new Date().toISOString()} — НЕ КОММИТИТЬ.
# После правки SITE_URL/API_EXTERNAL_URL/NGINX_PORT под стенд: docker compose up -d.

# --- Секреты ---
POSTGRES_PASSWORD=${postgresPassword}
PGRST_PASSWORD=${pgrstPassword}
JWT_SECRET=${jwtSecret}

# --- JWT-ключи (подписаны JWT_SECRET; при ротации секрета — перегенерировать) ---
# anon — публичный, вшивается во фронт при сборке:
#   flutter build web --release --dart-define=SUPABASE_ANON_KEY=<значение>
SUPABASE_ANON_KEY=${anonKey}
# service_role — СЕКРЕТНЫЙ: обходит RLS, только для админ-операций
SUPABASE_SERVICE_KEY=${serviceKey}

# --- Стенд (замени под своё окружение) ---
SITE_URL=http://localhost:8088
API_EXTERNAL_URL=http://localhost:8088
ADDITIONAL_REDIRECT_URLS=
NGINX_BIND=0.0.0.0
NGINX_PORT=8088
DB_BIND=127.0.0.1
DB_PORT=54322

# --- Режим ---
APPLY_SEED=true          # демо-данные; для чистого прода заказчика = false
DISABLE_SIGNUP=true      # саморегистрация закрыта; пользователей заводит админ (README)

# Каталог собранного фронтенда: в репо frontend/build/web, в бандле — ../frontend
FRONTEND_DIR=../frontend/build/web
`);
