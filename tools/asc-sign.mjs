// Signing for the TestFlight upload, made fresh on each run through the App Store Connect API,
// so there are no certificates to export or keep in step.
//   node tools/asc-sign.mjs make     a distribution certificate (into a temporary keychain) and
//                                    an App Store profile for the app, both named for this run
//   node tools/asc-sign.mjs cleanup  removes the temporary keychain
// The certificate is NOT revoked after the upload: App Review checks a build's signature again
// when it's submitted, and a build signed by a revoked certificate fails with ITMS-90035
// "Invalid Signature". Apple allows only a few distribution certificates, so "make" first revokes
// old ones it made itself, keeping the one that signed a build that's in or waiting for review.
// Certificates for the team's other apps are never touched.
// Xcode's own automatic signing can't do this on a fresh account: it wants a registered iPhone
// before it will make anything, even for a build that's only going to the App Store.
// Needs ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 and BUNDLE_ID; writes what it made to GITHUB_ENV.
import { createPrivateKey, sign } from "node:crypto";
import { execFileSync } from "node:child_process";
import { writeFileSync, appendFileSync, mkdirSync, readFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";

const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, BUNDLE_ID = "com.touringgroup.rooms", GITHUB_ENV, GITHUB_RUN_NUMBER = "local" } = process.env;
const b64u = b => Buffer.from(b).toString("base64url");
function token() {
  const now = Math.floor(Date.now() / 1000);
  const head = b64u(JSON.stringify({ alg:"ES256", kid:ASC_KEY_ID.trim(), typ:"JWT" }));
  const body = b64u(JSON.stringify({ iss:ASC_ISSUER_ID.trim(), iat:now, exp:now + 1100, aud:"appstoreconnect-v1" }));
  const sig = sign("sha256", Buffer.from(`${head}.${body}`), { key:createPrivateKey(ASC_KEY_P8.trim()), dsaEncoding:"ieee-p1363" });
  return `${head}.${body}.${b64u(sig)}`; }
/* Apple's API now and then answers 500 (or 429) for a request that is fine; making the
   profile failed that way once. Those are tried again a few times before giving up. */
async function api(method, path, body, tries = 4) {
  for (let i = 1; ; i++) {
    try { return await apiOnce(method, path, body); }
    catch (e) { if (i >= tries || !/→ (5\d\d|429):/.test(e.message)) throw e;
      console.log(`${e.message.slice(0, 120)} — trying again (${i} of ${tries - 1})`);
      await new Promise(r => setTimeout(r, 5000 * i * i)); } } }
async function apiOnce(method, path, body) {
  const r = await fetch(`https://api.appstoreconnect.apple.com${path}`, { method,
    headers:{ Authorization:`Bearer ${token()}`, "Content-Type":"application/json" }, body:body ? JSON.stringify(body) : undefined });
  const text = await r.text(); const j = text ? JSON.parse(text) : {};
  if (!r.ok) throw new Error(`${method} ${path} → ${r.status}: ${(j.errors || []).map(e => e.detail || e.title).join("; ") || text.slice(0, 300)}`);
  return j; }
const env = (k, v) => { if (GITHUB_ENV) appendFileSync(GITHUB_ENV, `${k}=${v}\n`); console.log(`${k}=${v}`); };
const sh = (cmd, args, opts = {}) => execFileSync(cmd, args, { stdio:["ignore", "pipe", "inherit"], ...opts }).toString();

async function make() {
  const dir = join(tmpdir(), "rooms-sign"); mkdirSync(dir, { recursive:true });
  /* the app's id, with push switched on for it */
  const ids = await api("GET", `/v1/bundleIds?filter[identifier]=${encodeURIComponent(BUNDLE_ID)}&limit=5`);
  const bundle = (ids.data || []).find(b => b.attributes.identifier === BUNDLE_ID);
  if (!bundle) throw new Error(`No app id ${BUNDLE_ID} in Certificates, Identifiers & Profiles. Register it there first.`);
  const caps = await api("GET", `/v1/bundleIds/${bundle.id}/bundleIdCapabilities`);
  if (!(caps.data || []).some(c => c.attributes.capabilityType === "PUSH_NOTIFICATIONS")) {
    await api("POST", "/v1/bundleIdCapabilities", { data:{ type:"bundleIdCapabilities", attributes:{ capabilityType:"PUSH_NOTIFICATIONS" },
      relationships:{ bundleId:{ data:{ type:"bundleIds", id:bundle.id } } } } });
    console.log("switched on push for the app id"); }
  /* links to rooms.jordandf1.workers.dev open the app (the entitlement asks for it, so the
     profile must carry it) */
  if (!(caps.data || []).some(c => c.attributes.capabilityType === "ASSOCIATED_DOMAINS")) {
    await api("POST", "/v1/bundleIdCapabilities", { data:{ type:"bundleIdCapabilities", attributes:{ capabilityType:"ASSOCIATED_DOMAINS" },
      relationships:{ bundleId:{ data:{ type:"bundleIds", id:bundle.id } } } } });
    console.log("switched on associated domains for the app id"); }
  await makeRoom();
  /* a distribution certificate from a key made here; LibreSSL (/usr/bin/openssl) writes a .p12
     the macOS keychain can read */
  sh("/usr/bin/openssl", ["req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", join(dir, "dist.key"), "-out", join(dir, "dist.csr"), "-subj", `/CN=Rooms TestFlight ${GITHUB_RUN_NUMBER}`]);
  const cert = await api("POST", "/v1/certificates", { data:{ type:"certificates", attributes:{ certificateType:"DISTRIBUTION", csrContent:readFileSync(join(dir, "dist.csr"), "utf8") } } })
    .catch(e => { if (keptForReview) throw new Error(`Couldn't make a distribution certificate: the team is at Apple's limit and ours is held by the version in review (${keptForReview}). Revoking it would fail that review, so run this again once it's approved. (${e.message})`);
      throw new Error(`Couldn't make a distribution certificate. If the team is at Apple's limit because of the other apps' certificates, revoke one you no longer need in Certificates, Identifiers & Profiles and run this again. (${e.message})`); });
  env("ASC_CERT_ID", cert.data.id);
  writeFileSync(join(dir, "dist.cer"), Buffer.from(cert.data.attributes.certificateContent, "base64"));
  sh("/usr/bin/openssl", ["x509", "-inform", "DER", "-in", join(dir, "dist.cer"), "-out", join(dir, "dist.pem")]);
  sh("/usr/bin/openssl", ["pkcs12", "-export", "-inkey", join(dir, "dist.key"), "-in", join(dir, "dist.pem"), "-out", join(dir, "dist.p12"), "-passout", "pass:rooms"]);
  const kc = join(dir, "rooms.keychain-db"), pw = "rooms-ci";
  sh("security", ["create-keychain", "-p", pw, kc]);
  sh("security", ["set-keychain-settings", "-lut", "3600", kc]);
  sh("security", ["unlock-keychain", "-p", pw, kc]);
  sh("security", ["import", join(dir, "dist.p12"), "-k", kc, "-P", "rooms", "-T", "/usr/bin/codesign", "-T", "/usr/bin/security"]);
  sh("security", ["set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", pw, kc]);
  const list = sh("security", ["list-keychains", "-d", "user"]).split("\n").map(s => s.trim().replace(/^"|"$/g, "")).filter(Boolean);
  sh("security", ["list-keychains", "-d", "user", "-s", kc, ...list]);
  env("ROOMS_KEYCHAIN", kc);
  /* an App Store profile for the app, signed by that certificate */
  const name = `Rooms TestFlight ${GITHUB_RUN_NUMBER}`;
  const prof = await api("POST", "/v1/profiles", { data:{ type:"profiles", attributes:{ name, profileType:"IOS_APP_STORE" },
    relationships:{ bundleId:{ data:{ type:"bundleIds", id:bundle.id } }, certificates:{ data:[{ type:"certificates", id:cert.data.id }] } } } });
  const uuid = prof.data.attributes.uuid, content = Buffer.from(prof.data.attributes.profileContent, "base64");
  for (const d of [join(homedir(), "Library/MobileDevice/Provisioning Profiles"), join(homedir(), "Library/Developer/Xcode/UserData/Provisioning Profiles")]) {
    mkdirSync(d, { recursive:true }); writeFileSync(join(d, `${uuid}.mobileprovision`), content); }
  env("ASC_PROFILE_ID", prof.data.id); env("ASC_PROFILE_NAME", name); env("ASC_PROFILE_UUID", uuid);
  /* the widget extension has its own app id and needs its own profile, signed by the same certificate */
  const WIDGET_ID = BUNDLE_ID + ".widget";
  let wb = ((await api("GET", `/v1/bundleIds?filter[identifier]=${encodeURIComponent(WIDGET_ID)}&limit=5`)).data || []).find(b => b.attributes.identifier === WIDGET_ID);
  if (!wb) { wb = (await api("POST", "/v1/bundleIds", { data:{ type:"bundleIds", attributes:{ identifier:WIDGET_ID, name:"Rooms Widget", platform:"IOS" } } })).data; console.log("registered the widget's app id"); }
  const wname = `Rooms Widget ${GITHUB_RUN_NUMBER}`;
  const wprof = await api("POST", "/v1/profiles", { data:{ type:"profiles", attributes:{ name:wname, profileType:"IOS_APP_STORE" },
    relationships:{ bundleId:{ data:{ type:"bundleIds", id:wb.id } }, certificates:{ data:[{ type:"certificates", id:cert.data.id }] } } } });
  const wuuid = wprof.data.attributes.uuid, wcontent = Buffer.from(wprof.data.attributes.profileContent, "base64");
  for (const d of [join(homedir(), "Library/MobileDevice/Provisioning Profiles"), join(homedir(), "Library/Developer/Xcode/UserData/Provisioning Profiles")]) {
    mkdirSync(d, { recursive:true }); writeFileSync(join(d, `${wuuid}.mobileprovision`), wcontent); }
  env("ASC_WIDGET_PROFILE_NAME", wname);
  /* and so does the share extension ("Rooms" in the share sheet) */
  const SHARE_ID = BUNDLE_ID + ".share";
  let sb = ((await api("GET", `/v1/bundleIds?filter[identifier]=${encodeURIComponent(SHARE_ID)}&limit=5`)).data || []).find(b => b.attributes.identifier === SHARE_ID);
  if (!sb) { sb = (await api("POST", "/v1/bundleIds", { data:{ type:"bundleIds", attributes:{ identifier:SHARE_ID, name:"Rooms Share", platform:"IOS" } } })).data; console.log("registered the share extension's app id"); }
  const sname = `Rooms Share ${GITHUB_RUN_NUMBER}`;
  const sprof = await api("POST", "/v1/profiles", { data:{ type:"profiles", attributes:{ name:sname, profileType:"IOS_APP_STORE" },
    relationships:{ bundleId:{ data:{ type:"bundleIds", id:sb.id } }, certificates:{ data:[{ type:"certificates", id:cert.data.id }] } } } });
  const suuid = sprof.data.attributes.uuid, scontent = Buffer.from(sprof.data.attributes.profileContent, "base64");
  for (const d of [join(homedir(), "Library/MobileDevice/Provisioning Profiles"), join(homedir(), "Library/Developer/Xcode/UserData/Provisioning Profiles")]) {
    mkdirSync(d, { recursive:true }); writeFileSync(join(d, `${suuid}.mobileprovision`), scontent); }
  env("ASC_SHARE_PROFILE_NAME", sname); }

/* room for this run's certificate. A build's signer is the certificate made last before it was
   uploaded (a certificate lives a year, so it was made a year before it expires) */
const madeAt = c => new Date(c.attributes.expirationDate).getTime() - 365 * 864e5;
const OURS = /^Rooms (TestFlight|Widget|Share) /;
let keptForReview = "";
async function makeRoom() {
  /* Other apps share this Apple team, so only certificates this script made are ever revoked.
     Ours are the ones our own profiles ("Rooms TestFlight 41", ...) were signed with; a profile
     stays listed (as invalid) after its certificate goes, so the link survives. Of ours, one is
     kept: the one that signed a build in (or waiting for) review, else the one on a version being
     prepared, else the newest. A TestFlight-only build doesn't need its certificate afterwards. */
  const profs = (await api("GET", "/v1/profiles?filter[profileType]=IOS_APP_STORE&include=certificates&limit=200")).data || [];
  const mine = new Set(profs.filter(p => OURS.test(p.attributes.name)).flatMap(p => (p.relationships?.certificates?.data || []).map(c => c.id)));
  /* the list above is capped and shared with the team's other apps, so the last runs' own
     profiles are also looked up by name: losing track of ours would leave no room to sign */
  const run = Number(GITHUB_RUN_NUMBER) || 0;
  for (let n = run - 1; n >= Math.max(1, run - 12); n--) {
    const byName = (await api("GET", `/v1/profiles?filter[name]=${encodeURIComponent(`Rooms TestFlight ${n}`)}&include=certificates`).catch(() => ({}))).data || [];
    for (const p of byName) for (const c of p.relationships?.certificates?.data || []) mine.add(c.id);
  }
  const all = ((await api("GET", "/v1/certificates?filter[certificateType]=DISTRIBUTION&limit=50")).data || []).sort((a, b) => madeAt(b) - madeAt(a));
  const certs = all.filter(c => mine.has(c.id));
  console.log(`${all.length} distribution certificates on the team, ${certs.length} made for Print Run; the others are left alone`);
  let keep = null;
  try {
    const app = (await api("GET", `/v1/apps?filter[bundleId]=${encodeURIComponent(BUNDLE_ID)}`)).data?.[0];
    const versions = app ? (await api("GET", `/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS&limit=200`)).data || [] : [];
    /* once approved (waiting for the Release button) review has finished with the signature,
       so that certificate can go; only one still to be reviewed holds it */
    const rank = v => /WAITING_FOR_REVIEW|IN_REVIEW/.test(v.attributes.appStoreState || "") ? 0
      : /PREPARE_FOR_SUBMISSION|READY_FOR_REVIEW|DEVELOPER_REJECTED|REJECTED/.test(v.attributes.appStoreState || "") ? 1 : 9;
    for (const v of versions.filter(v => rank(v) < 9).sort((a, b) => rank(a) - rank(b))) {
      const b = (await api("GET", `/v1/appStoreVersions/${v.id}/build`).catch(() => ({}))).data;
      if (!b) continue;
      const up = new Date(b.attributes.uploadedDate).getTime(), signer = certs.find(c => madeAt(c) <= up + 60e3);
      if (signer) { keep = signer; if (rank(v) === 0) keptForReview = `${v.attributes.versionString}, build ${b.attributes.version}`; console.log(`keeping the certificate that signed build ${b.attributes.version} (on version ${v.attributes.versionString}, ${v.attributes.appStoreState})`); break; } }
  } catch (e) { console.log(`couldn't check versions (${e.message.slice(0, 120)}); keeping the newest certificate`); keep = certs[0]; }
  /* nothing in review needs one: ours all go, so the team has room for this run's. Apps already
     on the App Store or TestFlight are re-signed by Apple and don't depend on it */
  for (const c of certs.filter(c => c.id !== keep?.id))
    await api("DELETE", `/v1/certificates/${c.id}`).then(() => console.log(`revoked an old Print Run certificate (expiring ${c.attributes.expirationDate.slice(0, 10)})`), e => console.log(String(e)));
  /* profiles of earlier runs whose certificate has gone are no use to anyone */
  for (const p of profs.filter(p => OURS.test(p.attributes.name) && p.attributes.profileState !== "ACTIVE"))
    await api("DELETE", `/v1/profiles/${p.id}`).then(() => console.log(`deleted the old profile "${p.attributes.name}"`), () => {}); }

/* read only: every distribution certificate on the team, which app's profiles use it, and
   which of the team's apps have a version in review */
async function list() {
  const all = ((await api("GET", "/v1/certificates?filter[certificateType]=DISTRIBUTION&limit=50")).data || []).sort((a, b) => madeAt(b) - madeAt(a));
  const pr = await api("GET", "/v1/profiles?include=certificates,bundleId&limit=200");
  const bundles = Object.fromEntries((pr.included || []).filter(x => x.type === "bundleIds").map(b => [b.id, `${b.attributes.name} (${b.attributes.identifier})`]));
  console.log(`${all.length} distribution certificates on the team`);
  for (const c of all) {
    const used = (pr.data || []).filter(p => (p.relationships?.certificates?.data || []).some(x => x.id === c.id));
    const apps = [...new Set(used.map(p => bundles[p.relationships?.bundleId?.data?.id] || "?"))];
    console.log(`- "${c.attributes.displayName || c.attributes.name}", made ${new Date(madeAt(c)).toISOString().slice(0, 16)}, expires ${c.attributes.expirationDate.slice(0, 10)}`);
    console.log(`    profiles: ${used.map(p => `${p.attributes.name} [${p.attributes.profileState}]`).join(", ") || "none"}`);
    console.log(`    apps: ${apps.join(", ") || "none found"}`); }
  for (const a of (await api("GET", "/v1/apps?limit=50")).data || []) {
    const v = (await api("GET", `/v1/apps/${a.id}/appStoreVersions?filter[platform]=IOS&limit=5`).catch(() => ({}))).data || [];
    console.log(`app ${a.attributes.name} (${a.attributes.bundleId}): ${v.map(x => `${x.attributes.versionString} ${x.attributes.appStoreState}`).join(", ") || "no versions"}`); } }

/* asked for by hand when the team's other apps hold both slots: the oldest certificate that
   isn't Print Run's goes, and only while none of the team's other apps has a version in review
   (a build being reviewed needs the certificate that signed it). Their builds already on the
   App Store or TestFlight don't depend on it. */
async function free() {
  const profs = (await api("GET", "/v1/profiles?include=certificates&limit=200")).data || [];
  const mine = new Set(profs.filter(p => OURS.test(p.attributes.name)).flatMap(p => (p.relationships?.certificates?.data || []).map(c => c.id)));
  const all = ((await api("GET", "/v1/certificates?filter[certificateType]=DISTRIBUTION&limit=50")).data || []).sort((a, b) => madeAt(a) - madeAt(b));
  if (all.length < 2) { console.log(`only ${all.length} distribution certificate on the team: there's room already`); return; }
  for (const a of (await api("GET", "/v1/apps?limit=50")).data || []) {
    if (a.attributes.bundleId === BUNDLE_ID) continue;
    const v = (await api("GET", `/v1/apps/${a.id}/appStoreVersions?filter[platform]=IOS&limit=5`)).data || [];
    const busy = v.find(x => /WAITING_FOR_REVIEW|IN_REVIEW/.test(x.attributes.appStoreState || ""));
    if (busy) throw new Error(`${a.attributes.name} ${busy.attributes.versionString} is in review, so its certificates are left alone`); }
  const c = all.find(c => !mine.has(c.id));
  if (!c) { console.log("every certificate is Print Run's: make will sort it out"); return; }
  const used = profs.filter(p => (p.relationships?.certificates?.data || []).some(x => x.id === c.id)).map(p => p.attributes.name);
  await api("DELETE", `/v1/certificates/${c.id}`);
  console.log(`revoked the certificate made ${new Date(madeAt(c)).toISOString().slice(0, 16)} (used by ${used.join(", ") || "no profile"})`); }

async function cleanup() {
  /* the certificate and profile stay: see the top of this file */
  const { ROOMS_KEYCHAIN } = process.env;
  if (ROOMS_KEYCHAIN) try { sh("security", ["delete-keychain", ROOMS_KEYCHAIN]); } catch {} }

const what = process.argv[2];
(what === "make" ? make() : what === "cleanup" ? cleanup() : what === "list" ? list() : what === "free" ? free() : Promise.reject(new Error("make, list or cleanup")))
  .catch(e => { console.log(`::error::${e.message}`); process.exit(1); });
