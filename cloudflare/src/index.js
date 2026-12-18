// Health Cloud: Garmin Connect Personal API -> Cloudflare KV -> private watchface endpoint.
// No credentials or health values are logged. All times are UTC; Sao Paulo is UTC-3.
const GARMIN = 'https://personal.connectapi.garmin.com';
const TOKEN = '/personalapitoken-service/personal-api/personal-api-key/token';
const DATA_KEY = 'healthcloud:latest';
const TZ = 'America/Sao_Paulo';
const JSON_HEADERS = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };

function localParts(now) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', hourCycle: 'h23'
  }).formatToParts(now);
  const p = Object.fromEntries(parts.map(x => [x.type, x.value]));
  return { day: `${p.year}-${p.month}-${p.day}`, hour: Number(p.hour), minute: Number(p.minute) };
}
function integerOrNull(v) {
  return typeof v === 'number' && Number.isFinite(v) && v >= 0 ? Math.round(v) : null;
}
function jsonResponse(body, status=200) {
  return new Response(JSON.stringify(body), { status, headers: JSON_HEADERS });
}
function safeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let diff = 0;
  for (let i=0;i<a.length;i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
async function garminToken(env) {
  const r = await fetch(GARMIN + TOKEN, {
    method: 'POST', headers: { Authorization: `ApiKey ${env.GARMIN_API_KEY}` },
    signal: AbortSignal.timeout(15000)
  });
  if (!r.ok) throw new Error(`Garmin token HTTP ${r.status}`);
  const jwt = (await r.text()).trim();
  if (jwt.split('.').length !== 3 || jwt.length < 100) throw new Error('Unexpected token format');
  return jwt;
}
async function garminGet(jwt, path, params={}) {
  const u = new URL(GARMIN + path);
  for (const [k,v] of Object.entries(params)) u.searchParams.set(k,v);
  const r = await fetch(u, {
    headers: { Authorization: `Bearer ${jwt}`, Accept: 'application/json' },
    signal: AbortSignal.timeout(15000)
  });
  if (!r.ok) throw new Error(`Garmin data HTTP ${r.status}`);
  return r.json();
}
function scoreFrom(sleep, day) {
  if (!sleep || sleep.calendarDate !== day) return null;
  return integerOrNull(sleep.sleepScores?.overall?.value);
}
function normalize(old) {
  if (!old || typeof old !== 'object') return {};
  return old;
}
async function refresh(env, now=new Date(), forceSleep=false) {
  if (!env.GARMIN_API_KEY || !env.HEALTH_KV) throw new Error('Missing server bindings');
  const {day, hour, minute} = localParts(now);
  const old = normalize(JSON.parse((await env.HEALTH_KV.get(DATA_KEY)) || '{}'));
  // Never reuse a previous day's hydration. Sleep can be retained with its date.
  const next = {
    date: day,
    water_ml: old.date === day ? old.water_ml ?? null : null,
    water_goal_ml: old.date === day ? old.water_goal_ml ?? null : null,
    water_updated_at: old.date === day ? old.water_updated_at ?? null : null,
    sleep_date: old.sleep_date ?? null,
    sleep_score: old.sleep_score ?? null,
    sleep_updated_at: old.sleep_updated_at ?? null,
    strength_week_start: old.strength_week_start ?? null,
    strength_elapsed_seconds: old.strength_week_start === new Date(new Date(day + 'T12:00:00Z').getTime() - ((new Date(day + 'T12:00:00Z').getUTCDay() + 6) % 7) * 86400000).toISOString().slice(0,10) ? old.strength_elapsed_seconds ?? null : null
  };
  // Check sleep only 04:00 through 12:00 Brasilia time, and stop after a valid
  // score whose calendarDate matches today. The scheduled trigger is every 30 min.
  const needSleep = (forceSleep || (hour >= 4 && (hour < 12 || (hour === 12 && minute === 0)))) && !(next.sleep_date === day && next.sleep_score !== null);
  const jwt = await garminToken(env);
  let changed = false;
  try {
    const water = await garminGet(jwt, `/usersummary-service/stats/hydration/daily/${day}/${day}`);
    const record = Array.isArray(water) ? water.find(x => x?.calendarDate === day) : null;
    if (record) {
      next.water_ml = integerOrNull(record.valueInML);
      next.water_goal_ml = integerOrNull(record.goalInML);
      next.water_updated_at = now.toISOString();
      changed = true;
    }
  } catch (e) {
    console.log('Hydration refresh failed; retaining prior same-day data');
  }
  if (needSleep) {
    try {
      const sleep = await garminGet(jwt, '/sleep-service/sleep/dailySleep', {date:day});
      const score = scoreFrom(sleep, day);
      if (score !== null && score <= 100) {
        next.sleep_date = day;
        next.sleep_score = score;
        next.sleep_updated_at = now.toISOString();
        changed = true;
      }
    } catch (e) {
      console.log('Sleep refresh failed; retry next scheduled slot');
    }
  }
  // HEALTHCLOUD_STRENGTH_CACHE_V1: refresh weekly strength total; retain previous valid result on API failure.
  try {
    const date = new Date(day + 'T12:00:00Z');
    const monday = new Date(date.getTime() - ((date.getUTCDay() + 6) % 7) * 86400000);
    const sunday = new Date(monday.getTime() + 6 * 86400000);
    const weekStart = monday.toISOString().slice(0,10);
    const weekEnd = sunday.toISOString().slice(0,10);
    let seconds = 0, valid = true;
    for (let offset = 0; offset < 500; offset += 100) {
      const page = await garminGet(jwt, '/activitylist-service/activities/search/activities', {startDate:weekStart,endDate:weekEnd,start:offset,limit:100});
      if (!Array.isArray(page)) throw new Error('Unexpected activity list');
      for (const a of page) {
        if (a?.activityType?.typeKey !== 'strength_training') continue;
        let elapsed = a.elapsedDuration;
        if (typeof elapsed !== 'number') {
          const detail = await garminGet(jwt, '/activity-service/activity/' + encodeURIComponent(a.activityId));
          elapsed = detail?.summaryDTO?.elapsedDuration ?? detail?.elapsedDuration;
        }
        if (typeof elapsed !== 'number' || !Number.isFinite(elapsed) || elapsed < 0) valid = false;
        else seconds += elapsed;
      }
      if (page.length < 100) break;
    }
    if (valid) {
      next.strength_week_start = weekStart;
      next.strength_elapsed_seconds = Math.round(seconds);
      changed = true;
    }
  } catch (e) { console.log('Strength refresh failed; retaining prior value for same week'); }
  // Update date even if no data: prevents showing yesterday's hydration as today's.
  if (changed || old.date !== day) await env.HEALTH_KV.put(DATA_KEY, JSON.stringify(next));
  return { refreshed: changed, sleep_checked: needSleep, day };
}
export default {
  async scheduled(controller, env, ctx) {
    // Cloudflare Cron Triggers are UTC. Run at :00 and :30, including overnight.
    try { await refresh(env, new Date(controller.scheduledTime)); }
    catch (e) { console.log('Scheduled refresh failed; will retry next slot'); }
  },
  async fetch(request, env, ctx) {
    const path = new URL(request.url).pathname;
    if (path === '/health') return jsonResponse({status:'ok'});
    // Uma sincronizacao inicial sob demanda, protegida pelo mesmo segredo
    // usado no endpoint privado. Nao expoe nem registra dados de saude.
    if (path === '/v1/bootstrap' && request.method === 'POST') {
      if (!env.WATCH_ACCESS_TOKEN ||
          !safeEqual(request.headers.get('x-healthcloud-key'), env.WATCH_ACCESS_TOKEN)) {
        return jsonResponse({error:'unauthorized'},401);
      }
      try {
        const result = await refresh(env, new Date(), true);
        return jsonResponse({status:'completed', ...result});
      } catch (e) {
        return jsonResponse({error:'refresh_failed'},503);
      }
    }

    if (path !== '/v1/metrics' || request.method !== 'GET') return jsonResponse({error:'not_found'},404);
    if (!env.WATCH_ACCESS_TOKEN || !safeEqual(request.headers.get('x-healthcloud-key'), env.WATCH_ACCESS_TOKEN)) {
      return jsonResponse({error:'unauthorized'},401);
    }
    const raw = await env.HEALTH_KV.get(DATA_KEY);
    if (!raw) return jsonResponse({error:'not_ready'},503);
    const v = JSON.parse(raw);
    const today = localParts(new Date()).day;
    return jsonResponse({
      date: today,
      water_ml: v.date === today ? v.water_ml ?? null : null,
      water_goal_ml: v.date === today ? v.water_goal_ml ?? null : null,
      sleep_date: v.sleep_date ?? null,
      sleep_score: v.sleep_score ?? null,
      strength_elapsed_seconds: v.strength_week_start === new Date(new Date(today + 'T12:00:00Z').getTime() - ((new Date(today + 'T12:00:00Z').getUTCDay() + 6) % 7) * 86400000).toISOString().slice(0,10) ? v.strength_elapsed_seconds ?? null : null,
      water_updated_at: v.date === today ? v.water_updated_at ?? null : null,
      sleep_updated_at: v.sleep_updated_at ?? null
    });
  }
};
export { localParts, scoreFrom, integerOrNull, refresh };
