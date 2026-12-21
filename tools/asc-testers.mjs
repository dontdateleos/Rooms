// Read-only: where public testing stands for each app in the account. For every app it prints the
// tester groups (is the public link on, how many testers) and, for the newest builds in each
// outside group, Apple's beta review state. Also the App Store version states. Changes nothing.
//   node tools/asc-testers.mjs
// Needs ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8.
import { createPrivateKey, sign } from "node:crypto";
const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 } = process.env;
const BUNDLES = (process.env.BUNDLES || "com.touringgroup.rooms,com.touringgroup.dogfood").split(",");
const b64u = b => Buffer.from(b).toString("base64url");
function token() { const now = Math.floor(Date.now() / 1000);
  const head = b64u(JSON.stringify({ alg: "ES256", kid: ASC_KEY_ID.trim(), typ: "JWT" }));
  const body = b64u(JSON.stringify({ iss: ASC_ISSUER_ID.trim(), iat: now, exp: now + 1100, aud: "appstoreconnect-v1" }));
  return `${head}.${body}.${b64u(sign("sha256", Buffer.from(`${head}.${body}`), { key: createPrivateKey(ASC_KEY_P8.trim()), dsaEncoding: "ieee-p1363" }))}`; }
async function get(path) {
  const r = await fetch(`https://api.appstoreconnect.apple.com${path}`, { headers: { Authorization: `Bearer ${token()}` } });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${path.split("?")[0]} → ${r.status}: ${(j.errors || []).map(e => e.detail || e.title).join("; ")}`);
  return j; }
const tryGet = async p => { try { return await get(p); } catch (e) { console.log(`   (could not read: ${e.message})`); return { data: [] }; } };

for (const bundle of BUNDLES) {
  const app = (await get(`/v1/apps?filter[bundleId]=${bundle}`)).data?.[0];
  if (!app) { console.log(`\n== ${bundle}: not found`); continue; }
  console.log(`\n== ${app.attributes.name} (${bundle})`);
  const versions = (await tryGet(`/v1/apps/${app.id}/appStoreVersions?limit=5`)).data;
  for (const v of versions) console.log(`   App Store version ${v.attributes.versionString}: ${v.attributes.appStoreState || v.attributes.appVersionState}`);
  const groups = (await tryGet(`/v1/apps/${app.id}/betaGroups?limit=50`)).data;
  for (const g of groups) { const a = g.attributes;
    console.log(`   Group "${a.name}": ${a.isInternalGroup ? "internal" : "outside testers"}; public link ${a.publicLinkEnabled ? "ON " + a.publicLink : "off"}${a.publicLinkLimitEnabled ? `, limit ${a.publicLinkLimit}` : ""}`);
    const testers = await tryGet(`/v1/betaGroups/${g.id}/betaTesters?limit=200`);
    console.log(`      testers in group: ${testers.data.length}`);
    if (a.isInternalGroup) continue;
    const builds = await tryGet(`/v1/betaGroups/${g.id}/builds?limit=20`);
    const rows = [];
    for (const b of builds.data) {
      const d = (await tryGet(`/v1/builds/${b.id}/buildBetaDetail`)).data?.attributes || {};
      const pre = (await tryGet(`/v1/builds/${b.id}/preReleaseVersion`)).data?.attributes || {};
      rows.push({ n: Number(b.attributes.version) || 0, line: `      build ${pre.version || "?"} (${b.attributes.version}), uploaded ${b.attributes.uploadedDate?.slice(0, 16)}, expired ${b.attributes.expired}: outside testers → ${d.externalBuildState}; internal → ${d.internalBuildState}` }); }
    rows.sort((x, y) => y.n - x.n).slice(0, 4).forEach(r => console.log(r.line));
    if (!rows.length) console.log("      no builds in this group"); } }
