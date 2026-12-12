// usage: SUPABASE_URL=.. SUPABASE_SERVICE_KEY=.. BASE_URL=https://app.vercel.app node scripts/draw.mjs names.txt
import fs from 'node:fs';
import crypto from 'node:crypto';

const { SUPABASE_URL, SUPABASE_SERVICE_KEY, BASE_URL } = process.env;
if (!SUPABASE_URL || !SUPABASE_SERVICE_KEY || !BASE_URL) throw new Error('set SUPABASE_URL, SUPABASE_SERVICE_KEY, BASE_URL');

const names = fs.readFileSync(process.argv[2] || 'names.txt', 'utf8').split('\n').map((s) => s.trim()).filter(Boolean);
if (names.length < 3 || new Set(names).size !== names.length) throw new Error('need 3+ unique names');

const h = { apikey: SUPABASE_SERVICE_KEY, Authorization: `Bearer ${SUPABASE_SERVICE_KEY}`, 'Content-Type': 'application/json', Prefer: 'return=representation' };
const api = async (path, opts = {}) => {
  const r = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, { ...opts, headers: h });
  if (!r.ok) throw new Error(await r.text());
  return r.status === 204 ? null : r.json();
};

const existing = await api('participants?select=id&limit=1');
if (existing.length) throw new Error('already drawn. wipe the participants table to redo');

const token = () => crypto.randomBytes(18).toString('base64url');
const people = await api('participants', {
  method: 'POST',
  body: JSON.stringify(names.map((name) => ({ name, token: token() }))),
});

// one big cycle: everyone gives to the next person, so nobody gets themselves
const order = people.map((p) => p.id);
for (let i = order.length - 1; i > 0; i--) {
  const j = crypto.randomInt(i + 1);
  [order[i], order[j]] = [order[j], order[i]];
}
for (let i = 0; i < order.length; i++) {
  await api(`participants?id=eq.${order[i]}`, { method: 'PATCH', body: JSON.stringify({ giftee_id: order[(i + 1) % order.length] }) });
}

console.log('\nsend each person their own link (pairings are not printed):\n');
for (const p of people) console.log(`${p.name}: ${BASE_URL}/?t=${p.token}`);
