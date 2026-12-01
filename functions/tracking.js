"use strict";
// ══════════════════════════════════════════════════════════════════
// NavGati Operations server
//   traccarIngest  — receives every GPS position/event from Traccar,
//                    updates the live map and raises alerts
//                    (geofences, route deviation, unauthorised stops,
//                    over-speed, fuel drop/refuel, tamper, SOS).
//   fleetApi       — app requests: link trackers, tracking on/off and
//                    interval, trip history, reports, staff logins.
//   partnerIngest  — alerts from partners (Intangles engine health,
//                    AI dashcam events) in one simple format.
//   dailyExceptionReport — 07:00 IST summary of yesterday's alerts.
// All data is written under users/{ownerUid}/… (the fleet owner).
// ══════════════════════════════════════════════════════════════════

const admin = require("firebase-admin");
const {onRequest} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {defineSecret} = require("firebase-functions/params");
const {logger} = require("firebase-functions");

const REGION = "asia-south1";
const TRACCAR_URL = defineSecret("TRACCAR_URL");
const TRACCAR_USER = defineSecret("TRACCAR_USER");
const TRACCAR_PASSWORD = defineSecret("TRACCAR_PASSWORD");
const INGEST_TOKEN = defineSecret("TRACCAR_INGEST_TOKEN");
const PARTNER_TOKEN = defineSecret("PARTNER_INGEST_TOKEN");

const STAFF_ROLES = ["manager", "dispatcher", "accounts", "viewer"];
const MANAGE_ROLES = ["owner", "manager"];
const DEFAULTS = {
  stopAlertMin: 20, // unauthorised stop after this many minutes
  overspeedKmh: 60,
  fuelDropL: 15, // fuel fall while parked that counts as theft/drain
  fuelRiseL: 20, // fuel rise that counts as a refuel
  corridorWidthM: 2000, // allowed distance from an approved route
  intervalCommand: "", // tracker command for reporting interval, {sec}
};

const db = () => admin.firestore();
const FV = () => admin.firestore.FieldValue;
const TS = () => admin.firestore.Timestamp;

// ── small helpers ────────────────────────────────────────────────
function num(v, d = null) {
  const n = typeof v === "number" ? v : parseFloat(v);
  return Number.isFinite(n) ? n : d;
}
function phone10(raw) {
  const d = String(raw || "").replace(/\D/g, "");
  return d.length <= 10 ? d : d.slice(-10);
}
function istMonth(date) {
  return new Date(date.getTime() + 5.5 * 3600e3).toISOString().slice(0, 7);
}
function istHour(date) {
  return new Date(date.getTime() + 5.5 * 3600e3).getUTCHours();
}
function metres(a, b) {
  const R = 6371000;
  const toRad = (x) => (x * Math.PI) / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const s = Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(s));
}
// Distance (m) from point p to segment a-b, flat projection (fine < 50 km).
function toSegment(p, a, b) {
  const k = 111320;
  const cos = Math.cos((p.lat * Math.PI) / 180);
  const ax = (a.lng - p.lng) * k * cos;
  const ay = (a.lat - p.lat) * k;
  const bx = (b.lng - p.lng) * k * cos;
  const by = (b.lat - p.lat) * k;
  const dx = bx - ax;
  const dy = by - ay;
  const len2 = dx * dx + dy * dy;
  let t = len2 > 0 ? -(ax * dx + ay * dy) / len2 : 0;
  t = Math.max(0, Math.min(1, t));
  const x = ax + t * dx;
  const y = ay + t * dy;
  return Math.sqrt(x * x + y * y);
}
function toPolyline(p, pts) {
  if (!Array.isArray(pts) || pts.length === 0) return Infinity;
  if (pts.length === 1) return metres(p, pts[0]);
  let best = Infinity;
  for (let i = 0; i < pts.length - 1; i++) {
    best = Math.min(best, toSegment(p, pts[i], pts[i + 1]));
  }
  return best;
}
function median(arr) {
  const s = [...arr].sort((x, y) => x - y);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

// ── caches (per server instance, 60 s) ───────────────────────────
const cache = new Map();
async function cached(key, loader, ttlMs = 60000) {
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < ttlMs) return hit.value;
  const value = await loader();
  cache.set(key, {at: Date.now(), value});
  return value;
}
function forget(key) {
  cache.delete(key);
}

async function getLink(imei) {
  if (!imei) return null;
  return cached(`link:${imei}`, async () => {
    const s = await db().collection("trackerIndex").doc(imei).get();
    return s.exists ? s.data() : null;
  });
}
async function getOwnerSetup(ownerUid) {
  return cached(`owner:${ownerUid}`, async () => {
    const base = db().collection("users").doc(ownerUid);
    const [g, c, s] = await Promise.all([
      base.collection("geofences").get(),
      base.collection("corridors").get(),
      base.collection("opsSettings").doc("main").get(),
    ]);
    return {
      geofences: g.docs.map((d) => ({id: d.id, ...d.data()}))
          .filter((x) => num(x.lat) !== null && num(x.lng) !== null),
      corridors: c.docs.map((d) => ({id: d.id, ...d.data()}))
          .filter((x) => x.active !== false && Array.isArray(x.points) &&
            x.points.length > 0),
      settings: {...DEFAULTS, ...(s.exists ? s.data() : {})},
    };
  });
}

// ── Traccar REST ─────────────────────────────────────────────────
async function traccar(path, {method = "GET", body} = {}) {
  const base = TRACCAR_URL.value().trim().replace(/\/+$/, "");
  const auth = Buffer.from(
      `${TRACCAR_USER.value().trim()}:${TRACCAR_PASSWORD.value().trim()}`,
  ).toString("base64");
  const headers = {Authorization: `Basic ${auth}`, Accept: "application/json"};
  if (body !== undefined) headers["Content-Type"] = "application/json";
  const r = await fetch(base + path, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(25000),
  });
  const text = await r.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch (e) {
    data = text;
  }
  if (!r.ok) {
    const msg = typeof data === "string" ? data.slice(0, 200) : "";
    const err = new Error(`Tracking server error ${r.status} ${msg}`);
    err.status = r.status;
    throw err;
  }
  return data;
}

// ── alerts ───────────────────────────────────────────────────────
const TITLES = {
  route_deviation: "Route deviation",
  unauthorised_stop: "Unauthorised stop",
  overspeed: "Over-speed",
  fuel_drop: "Fuel drop",
  refuel: "Refuel",
  tamper: "Tracker tamper / power cut",
  sos: "SOS",
  geofence_enter: "Entered",
  geofence_exit: "Left",
  back_on_route: "Back on route",
  engine_health: "Engine health",
  driver_safety: "Driver safety",
};

async function raise(ownerUid, v, type, severity, message, extra = {}) {
  const ref = db().collection(`users/${ownerUid}/alerts`).doc();
  await ref.set({
    type,
    severity, // high | medium | info
    vehicleId: v.vehicleId || "",
    vehicleNo: v.vehicleNo || "",
    message,
    lat: v.lat ?? null,
    lng: v.lng ?? null,
    at: v.at ? TS().fromDate(v.at) : FV().serverTimestamp(),
    createdAt: FV().serverTimestamp(),
    acknowledged: false,
    ...extra,
  });
  if (severity === "high") {
    try {
      await admin.messaging().send({
        topic: `navgati_${ownerUid}`,
        notification: {
          title: `${TITLES[type] || "Alert"} — ${v.vehicleNo || ""}`.trim(),
          body: message.slice(0, 300),
        },
        data: {kind: "navgati_alert", alertId: ref.id, type},
        android: {
          priority: "high",
          notification: {channelId: "route_master_notifications"},
        },
      });
    } catch (e) {
      logger.warn("alert push failed", {ownerUid, err: e.message});
    }
  }
  return ref.id;
}

// ── position processing ──────────────────────────────────────────
async function handlePosition(device, position, event) {
  const imei = String((device && device.uniqueId) || "").trim();
  const link = await getLink(imei);
  if (!link || !link.ownerUid || !link.vehicleId) return "unlinked";
  if (link.trackingEnabled === false) return "tracking-off";
  const {ownerUid, vehicleId} = link;
  const vehicleNo = link.vehicleNo || "";

  const a = (position && position.attributes) || {};
  const lat = num(position && position.latitude);
  const lng = num(position && position.longitude);
  if (lat === null || lng === null || (lat === 0 && lng === 0)) return "no-fix";
  const at = new Date(position.fixTime || position.deviceTime ||
    position.serverTime || Date.now());
  const speedKmh = (num(position.speed, 0) || 0) * 1.852; // knots → km/h
  const ignition = typeof a.ignition === "boolean" ? a.ignition : null;

  // Fuel: attribute chosen per tracker, converted to litres if a tank is set.
  let fuelL = null;
  const fuelAttr = link.fuelAttr || "";
  let raw = fuelAttr ? a[fuelAttr] : (a.fuel ?? a.io201 ?? a.io270);
  raw = num(raw);
  if (raw !== null) {
    const maxRaw = num(link.fuelMaxRaw, 0);
    const tank = num(link.tankLitres, 0);
    fuelL = maxRaw > 0 && tank > 0 ? (raw / maxRaw) * tank : raw;
    fuelL = Math.round(fuelL * 10) / 10;
  }
  const odometerKm = num(a.totalDistance) !== null ? num(a.totalDistance) / 1000 :
    (num(a.odometer) !== null ? num(a.odometer) / 1000 : null);

  const stateRef = db().doc(`users/${ownerUid}/vehicleState/${vehicleId}`);
  const stateSnap = await stateRef.get();
  const st = stateSnap.exists ? stateSnap.data() : {};
  const lastFix = st.lastFix ? st.lastFix.toDate() : null;
  const isNewest = !lastFix || at > lastFix;

  if (isNewest) {
    const live = {
      vehicleId, vehicleNo, imei, lat, lng,
      speedKmh: Math.round(speedKmh),
      course: num(position.course, 0),
      ignition, fuelL, odometerKm,
      power: num(a.power), battery: num(a.battery),
      fixTime: TS().fromDate(at),
      updatedAt: FV().serverTimestamp(),
    };
    await db().doc(`users/${ownerUid}/vehicleLive/${vehicleId}`)
        .set(live, {merge: true});
  }

  // Old buffered positions (no signal near mines) update history only;
  // rules run on fresh data so alerts are not raised hours late.
  const ageMin = (Date.now() - at.getTime()) / 60000;
  if (!isNewest || ageMin > 30) {
    if (isNewest) await stateRef.set({lastFix: TS().fromDate(at)}, {merge: true});
    return "stored";
  }

  const setup = await getOwnerSetup(ownerUid);
  const S = setup.settings;
  const v = {vehicleId, vehicleNo, lat, lng, at};
  const p = {lat, lng};
  const next = {lastFix: TS().fromDate(at), lastLat: lat, lastLng: lng};
  const scoreInc = {};

  // 1. Geofences: entry / exit
  const inside = setup.geofences
      .filter((g) => metres(p, {lat: num(g.lat), lng: num(g.lng)}) <=
        (num(g.radiusM, 500) || 500))
      .map((g) => g.id);
  const before = Array.isArray(st.inside) ? st.inside : [];
  for (const g of setup.geofences) {
    const was = before.includes(g.id);
    const now = inside.includes(g.id);
    if (was === now) continue;
    const kind = now ? "enter" : "exit";
    await db().collection(`users/${ownerUid}/geofenceEvents`).add({
      vehicleId, vehicleNo, geofenceId: g.id, name: g.name || "",
      kind: g.type || "other", event: kind, at: TS().fromDate(at),
    });
    await raise(ownerUid, v, now ? "geofence_enter" : "geofence_exit", "info",
        `${vehicleNo} ${now ? "entered" : "left"} ${g.name || "a site"}.`,
        {geofenceId: g.id});
  }
  next.inside = inside;

  // 2. Unauthorised stop (stopped outside every approved site)
  if (speedKmh < 3) {
    const since = st.stopSince ? st.stopSince.toDate() : at;
    next.stopSince = TS().fromDate(since);
    const mins = (at - since) / 60000;
    if (inside.length === 0 && mins >= S.stopAlertMin && !st.stopAlerted) {
      await raise(ownerUid, v, "unauthorised_stop", "high",
          `${vehicleNo} has been stopped for ${Math.round(mins)} min ` +
          "outside any approved site.");
      next.stopAlerted = true;
    } else {
      next.stopAlerted = st.stopAlerted === true;
    }
  } else if (speedKmh >= 5) {
    next.stopSince = null;
    next.stopAlerted = false;
  }

  // 3. Route corridor deviation
  const myCorridors = setup.corridors.filter((c) =>
    !Array.isArray(c.vehicleIds) || c.vehicleIds.length === 0 ||
    c.vehicleIds.includes(vehicleId));
  if (myCorridors.length > 0) {
    let off = true;
    let nearest = Infinity;
    for (const c of myCorridors) {
      const pts = c.points.map((x) => ({lat: num(x.lat), lng: num(x.lng)}));
      const d = toPolyline(p, pts);
      nearest = Math.min(nearest, d);
      if (d <= (num(c.widthM) || S.corridorWidthM)) off = false;
    }
    if (off) {
      next.offCount = (st.offCount || 0) + 1;
      if (next.offCount >= 2 && !st.corridorAlerted) {
        await raise(ownerUid, v, "route_deviation", "high",
            `${vehicleNo} is ${(nearest / 1000).toFixed(1)} km away from ` +
            "its approved route.");
        next.corridorAlerted = true;
      } else {
        next.corridorAlerted = st.corridorAlerted === true;
      }
    } else {
      if (st.corridorAlerted) {
        await raise(ownerUid, v, "back_on_route", "info",
            `${vehicleNo} is back on its approved route.`);
      }
      next.offCount = 0;
      next.corridorAlerted = false;
    }
  }

  // 4. Over-speed (alert at most every 15 min; score every 2 min)
  if (speedKmh > S.overspeedKmh) {
    const lastA = st.lastOverspeedAlert ? st.lastOverspeedAlert.toDate() : null;
    if (!lastA || at - lastA > 15 * 60000) {
      await raise(ownerUid, v, "overspeed", "medium",
          `${vehicleNo} at ${Math.round(speedKmh)} km/h ` +
          `(limit ${S.overspeedKmh}).`);
      next.lastOverspeedAlert = TS().fromDate(at);
    }
    const lastS = st.lastOverspeedScore ? st.lastOverspeedScore.toDate() : null;
    if (!lastS || at - lastS > 2 * 60000) {
      scoreInc.overspeed = 1;
      next.lastOverspeedScore = TS().fromDate(at);
    }
  }

  // 5. Fuel: drop while parked = theft/drain; rise = refuel
  if (fuelL !== null) {
    const win = Array.isArray(st.fuelWin) ? st.fuelWin.slice(-4) : [];
    win.push(fuelL);
    next.fuelWin = win;
    if (win.length >= 3) {
      const m = median(win);
      let ref = num(st.fuelRef);
      if (ref === null || speedKmh >= 5) {
        ref = m; // moving: normal consumption follows the tank down
      } else if (m - ref >= S.fuelRiseL) {
        const litres = Math.round((m - ref) * 10) / 10;
        await db().collection(`users/${ownerUid}/fuelEvents`).add({
          vehicleId, vehicleNo, kind: "refuel", litres, lat, lng,
          at: TS().fromDate(at),
        });
        await raise(ownerUid, v, "refuel", "info",
            `${vehicleNo} refuelled about ${litres} L.`, {litres});
        ref = m;
      } else if (ref - m >= S.fuelDropL) {
        const litres = Math.round((ref - m) * 10) / 10;
        await db().collection(`users/${ownerUid}/fuelEvents`).add({
          vehicleId, vehicleNo, kind: "drop", litres, lat, lng,
          at: TS().fromDate(at),
        });
        await raise(ownerUid, v, "fuel_drop", "high",
            `${vehicleNo}: fuel fell about ${litres} L while parked.`,
            {litres});
        ref = m;
      }
      next.fuelRef = ref;
    }
  }

  // 6. Alarms from the tracker (tamper, power cut, SOS, harsh driving)
  const alarmText = String(
      (event && event.attributes && event.attributes.alarm) || a.alarm || "");
  const alarms = alarmText.split(",").map((x) => x.trim()).filter(Boolean);
  const lastTamper = st.lastTamper ? st.lastTamper.toDate() : null;
  for (const al of alarms) {
    if (["powerCut", "powerOff", "tampering", "lowBattery", "jamming"]
        .includes(al)) {
      if (!lastTamper || at - lastTamper > 30 * 60000) {
        await raise(ownerUid, v, "tamper", "high",
            `${vehicleNo}: tracker reported ${al}.`, {alarm: al});
        next.lastTamper = TS().fromDate(at);
      }
    } else if (al === "sos" || al === "accident") {
      await raise(ownerUid, v, "sos", "high",
          `${vehicleNo}: ${al === "sos" ? "SOS button pressed" :
            "possible accident"}.`, {alarm: al});
    } else if (al === "hardBraking") {
      scoreInc.harshBrake = (scoreInc.harshBrake || 0) + 1;
    } else if (al === "hardAcceleration") {
      scoreInc.harshAccel = (scoreInc.harshAccel || 0) + 1;
    } else if (al === "hardCornering") {
      scoreInc.harshCorner = (scoreInc.harshCorner || 0) + 1;
    }
  }

  // 7. Driver score counters: km driven and night driving
  if (st.lastLat !== undefined && st.lastFix) {
    const gapMin = (at - st.lastFix.toDate()) / 60000;
    const d = metres({lat: st.lastLat, lng: st.lastLng}, p);
    if (gapMin > 0 && gapMin <= 10 && d < 15000) {
      scoreInc.km = Math.round(d) / 1000;
      const h = istHour(at);
      if (speedKmh >= 5 && (h >= 22 || h < 5)) scoreInc.nightMin = gapMin;
    }
  }
  if (Object.keys(scoreInc).length > 0) {
    const inc = {};
    for (const [k, val] of Object.entries(scoreInc)) inc[k] = FV().increment(val);
    await db().doc(`users/${ownerUid}/driverScores/${istMonth(at)}_${vehicleId}`)
        .set({vehicleId, vehicleNo, month: istMonth(at), ...inc,
          updatedAt: FV().serverTimestamp()}, {merge: true});
  }

  await stateRef.set(next, {merge: true});
  return "processed";
}

exports.traccarIngest = onRequest({
  region: REGION,
  secrets: [INGEST_TOKEN],
  memory: "256MiB",
  maxInstances: 50,
  timeoutSeconds: 30,
  invoker: "public",
}, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).send("POST only");
    return;
  }
  const token = String(req.query.token || req.get("x-navgati-token") || "");
  if (!token || token !== INGEST_TOKEN.value().trim()) {
    res.status(401).send("bad token");
    return;
  }
  const body = req.body || {};
  const position = body.position || null;
  const event = body.event || null;
  if (!position) {
    res.status(200).send("ignored");
    return;
  }
  try {
    const out = await handlePosition(body.device || {}, position, event);
    res.status(200).send(out);
  } catch (e) {
    logger.error("traccarIngest failed", {err: e.message});
    res.status(200).send("error-logged"); // never make Traccar retry-storm
  }
});

// ── partner alerts (Intangles, dashcams) ─────────────────────────
// POST {source, imei | (ownerUid + vehicleId), type, severity, message,
//       lat, lng, at, mediaUrl, data}
exports.partnerIngest = onRequest({
  region: REGION,
  secrets: [PARTNER_TOKEN],
  memory: "256MiB",
  maxInstances: 10,
  invoker: "public",
}, async (req, res) => {
  const token = String(req.query.token || req.get("x-navgati-token") || "");
  if (req.method !== "POST" || !token ||
      token !== PARTNER_TOKEN.value().trim()) {
    res.status(401).send("not allowed");
    return;
  }
  const b = req.body || {};
  let ownerUid = String(b.ownerUid || "");
  let vehicleId = String(b.vehicleId || "");
  let vehicleNo = String(b.vehicleNo || "");
  if (b.imei) {
    const link = await getLink(String(b.imei));
    if (link) {
      ownerUid = link.ownerUid;
      vehicleId = link.vehicleId;
      vehicleNo = link.vehicleNo || vehicleNo;
    }
  }
  if (!ownerUid || !vehicleId) {
    res.status(404).send("vehicle not linked");
    return;
  }
  const source = String(b.source || "partner").slice(0, 40);
  const type = String(b.type || "engine_health").slice(0, 40);
  const severity = ["high", "medium", "info"].includes(b.severity) ?
    b.severity : "medium";
  const message = String(b.message || "Partner alert").slice(0, 500);
  const at = b.at ? new Date(b.at) : new Date();
  const id = await raise(ownerUid,
      {vehicleId, vehicleNo, lat: num(b.lat), lng: num(b.lng), at},
      type, severity, message,
      {source, mediaUrl: String(b.mediaUrl || "").slice(0, 1000),
        data: typeof b.data === "object" && b.data ? b.data : {}});
  if (source === "intangles" || type === "engine_health") {
    await db().collection(`users/${ownerUid}/healthAlerts`).doc(id).set({
      vehicleId, vehicleNo, source, severity, message,
      at: TS().fromDate(at), open: true,
    });
  }
  res.status(200).json({ok: true, id});
});

// ── app API ──────────────────────────────────────────────────────
async function caller(req) {
  const auth = req.get("Authorization") || "";
  const idToken = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  const t = await admin.auth().verifyIdToken(idToken);
  const isStaff = typeof t.ownerUid === "string" && t.ownerUid &&
    STAFF_ROLES.includes(t.navgatiRole);
  return {
    uid: t.uid,
    phone: t.phone_number || "",
    ownerUid: isStaff ? t.ownerUid : t.uid,
    role: isStaff ? t.navgatiRole : "owner",
    claims: t,
  };
}
function need(cond, msg, status = 400) {
  if (!cond) {
    const e = new Error(msg);
    e.status = status;
    throw e;
  }
}
async function trackerFor(ownerUid, vehicleId) {
  const s = await db().doc(`users/${ownerUid}/trackers/${vehicleId}`).get();
  need(s.exists, "No tracker is linked to this vehicle.", 404);
  return s.data();
}
function range(b) {
  const to = b.to ? new Date(b.to) : new Date();
  const from = b.from ? new Date(b.from) : new Date(to.getTime() - 24 * 3600e3);
  need(!isNaN(from) && !isNaN(to) && from < to, "Invalid date range.");
  need(to - from <= 7 * 24 * 3600e3, "Choose 7 days or less.");
  return {from: from.toISOString(), to: to.toISOString()};
}

const actions = {
  // Staff: tells the app which company this login works for.
  async myMembership(c) {
    const p10 = phone10(c.phone);
    const inv = p10 ? await db().doc(`staffInvites/${p10}`).get() : null;
    if (inv && inv.exists && inv.get("ownerUid") !== c.uid) {
      const ownerUid = inv.get("ownerUid");
      const role = STAFF_ROLES.includes(inv.get("role")) ?
        inv.get("role") : "viewer";
      const changed = c.claims.ownerUid !== ownerUid ||
        c.claims.navgatiRole !== role;
      if (changed) {
        await admin.auth().setCustomUserClaims(c.uid,
            {ownerUid, navgatiRole: role});
      }
      await db().doc(`users/${ownerUid}/staff/${p10}`).set({
        memberUid: c.uid, status: "active",
        joinedAt: FV().serverTimestamp(),
      }, {merge: true});
      return {ownerUid, role, refresh: changed};
    }
    if (c.claims.ownerUid) {
      await admin.auth().setCustomUserClaims(c.uid, null);
      return {ownerUid: c.uid, role: "owner", refresh: true};
    }
    return {ownerUid: c.uid, role: "owner", refresh: false};
  },

  async inviteStaff(c, b) {
    need(c.role === "owner", "Only the owner can add staff.", 403);
    const p10 = phone10(b.phone);
    need(p10.length === 10, "Enter a 10-digit mobile number.");
    const role = STAFF_ROLES.includes(b.role) ? b.role : "viewer";
    const ref = db().doc(`staffInvites/${p10}`);
    const ex = await ref.get();
    need(!ex.exists || ex.get("ownerUid") === c.ownerUid,
        "This number is already staff of another company.", 409);
    const name = String(b.name || "").slice(0, 80);
    await ref.set({ownerUid: c.ownerUid, role, name,
      invitedAt: FV().serverTimestamp()});
    await db().doc(`users/${c.ownerUid}/staff/${p10}`).set({
      phone10: p10, name, role, status: ex.exists ? "active" : "invited",
      invitedAt: FV().serverTimestamp(),
    }, {merge: true});
    return {ok: true};
  },

  async removeStaff(c, b) {
    need(c.role === "owner", "Only the owner can remove staff.", 403);
    const p10 = phone10(b.phone10 || b.phone);
    const ref = db().doc(`users/${c.ownerUid}/staff/${p10}`);
    const s = await ref.get();
    need(s.exists, "Staff member not found.", 404);
    const inv = await db().doc(`staffInvites/${p10}`).get();
    if (inv.exists && inv.get("ownerUid") === c.ownerUid) await inv.ref.delete();
    const memberUid = s.get("memberUid");
    if (memberUid) {
      await admin.auth().setCustomUserClaims(memberUid, null);
      await admin.auth().revokeRefreshTokens(memberUid);
    }
    await ref.set({status: "removed", removedAt: FV().serverTimestamp()},
        {merge: true});
    return {ok: true};
  },

  async linkTracker(c, b) {
    need(MANAGE_ROLES.includes(c.role), "Not allowed for your role.", 403);
    const imei = String(b.imei || "").replace(/\D/g, "");
    need(imei.length >= 10 && imei.length <= 20, "Enter the tracker IMEI.");
    const vehicleId = String(b.vehicleId || "");
    const vehicleNo = String(b.vehicleNo || "").slice(0, 30);
    need(vehicleId, "Vehicle missing.");
    const idx = db().doc(`trackerIndex/${imei}`);
    const ex = await idx.get();
    need(!ex.exists || ex.get("ownerUid") === c.ownerUid,
        "This tracker is registered to another company.", 409);
    let dev = null;
    const found = await traccar(`/api/devices?uniqueId=${imei}`);
    if (Array.isArray(found) && found.length > 0) {
      dev = found[0];
    } else {
      dev = await traccar("/api/devices", {method: "POST",
        body: {name: vehicleNo || imei, uniqueId: imei}});
    }
    const data = {ownerUid: c.ownerUid, vehicleId, vehicleNo, imei,
      traccarId: dev.id, trackingEnabled: true, intervalSec: 30,
      linkedAt: FV().serverTimestamp()};
    await idx.set(data, {merge: true});
    await db().doc(`users/${c.ownerUid}/trackers/${vehicleId}`)
        .set(data, {merge: true});
    forget(`link:${imei}`);
    return {ok: true, traccarId: dev.id};
  },

  async unlinkTracker(c, b) {
    need(MANAGE_ROLES.includes(c.role), "Not allowed for your role.", 403);
    const t = await trackerFor(c.ownerUid, String(b.vehicleId || ""));
    try {
      if (t.traccarId) await traccar(`/api/devices/${t.traccarId}`, {method: "DELETE"});
    } catch (e) {
      logger.warn("traccar delete failed", {err: e.message});
    }
    await db().doc(`trackerIndex/${t.imei}`).delete();
    await db().doc(`users/${c.ownerUid}/trackers/${b.vehicleId}`).delete();
    forget(`link:${t.imei}`);
    return {ok: true};
  },

  async setTracking(c, b) {
    need(MANAGE_ROLES.includes(c.role), "Not allowed for your role.", 403);
    const vehicleId = String(b.vehicleId || "");
    const t = await trackerFor(c.ownerUid, vehicleId);
    const upd = {};
    if (typeof b.enabled === "boolean") upd.trackingEnabled = b.enabled;
    const sec = num(b.intervalSec);
    if (sec !== null) upd.intervalSec = Math.max(10, Math.min(3600, sec));
    if (typeof b.fuelAttr === "string") upd.fuelAttr = b.fuelAttr.slice(0, 30);
    if (num(b.fuelMaxRaw) !== null) upd.fuelMaxRaw = num(b.fuelMaxRaw);
    if (num(b.tankLitres) !== null) upd.tankLitres = num(b.tankLitres);
    await db().doc(`trackerIndex/${t.imei}`).set(upd, {merge: true});
    await db().doc(`users/${c.ownerUid}/trackers/${vehicleId}`)
        .set(upd, {merge: true});
    forget(`link:${t.imei}`);
    let commandSent = false;
    if (upd.intervalSec) {
      const setup = await getOwnerSetup(c.ownerUid);
      const tpl = String(setup.settings.intervalCommand || "").trim();
      if (tpl && t.traccarId) {
        await traccar("/api/commands/send", {method: "POST", body: {
          deviceId: t.traccarId, type: "custom",
          attributes: {data: tpl.replace(/\{sec\}/g, String(upd.intervalSec))},
        }});
        commandSent = true;
      }
    }
    return {ok: true, commandSent};
  },

  async history(c, b) {
    const t = await trackerFor(c.ownerUid, String(b.vehicleId || ""));
    const r = range(b);
    const q = `deviceId=${t.traccarId}&from=${encodeURIComponent(r.from)}` +
      `&to=${encodeURIComponent(r.to)}`;
    const pos = await traccar(`/api/positions?${q}`);
    const list = Array.isArray(pos) ? pos : [];
    const step = Math.max(1, Math.ceil(list.length / 2000));
    const points = [];
    for (let i = 0; i < list.length; i += step) {
      const x = list[i];
      points.push({lat: x.latitude, lng: x.longitude,
        t: x.fixTime, kmh: Math.round((x.speed || 0) * 1.852)});
    }
    return {points};
  },

  async report(c, b) {
    const type = ["trips", "stops", "summary"].includes(b.type) ?
      b.type : "summary";
    const r = range(b);
    let ids = [];
    if (b.vehicleId) {
      ids = [(await trackerFor(c.ownerUid, String(b.vehicleId))).traccarId];
    } else {
      const all = await db().collection(`users/${c.ownerUid}/trackers`).get();
      ids = all.docs.map((d) => d.get("traccarId")).filter(Boolean);
    }
    if (ids.length === 0) return {rows: []};
    const q = ids.map((i) => `deviceId=${i}`).join("&") +
      `&from=${encodeURIComponent(r.from)}&to=${encodeURIComponent(r.to)}`;
    const rows = await traccar(`/api/reports/${type}?${q}`);
    return {rows: Array.isArray(rows) ? rows : []};
  },
};

exports.fleetApi = onRequest({
  region: REGION,
  secrets: [TRACCAR_URL, TRACCAR_USER, TRACCAR_PASSWORD],
  memory: "256MiB",
  maxInstances: 10,
  timeoutSeconds: 60,
  invoker: "public",
}, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).json({error: "POST only"});
    return;
  }
  let c;
  try {
    c = await caller(req);
  } catch (e) {
    res.status(401).json({error: "Please sign in again."});
    return;
  }
  const b = req.body || {};
  const fn = actions[b.action];
  if (!fn) {
    res.status(400).json({error: "Unknown action"});
    return;
  }
  try {
    const out = await fn(c, b);
    res.status(200).json(out || {});
  } catch (e) {
    logger.warn("fleetApi error", {action: b.action, err: e.message});
    res.status(e.status && e.status < 600 ? e.status : 500)
        .json({error: e.message || "Server error"});
  }
});

// ── 07:00 IST daily exception report ─────────────────────────────
exports.dailyExceptionReport = onSchedule({
  schedule: "0 7 * * *",
  timeZone: "Asia/Kolkata",
  region: REGION,
  memory: "512MiB",
  timeoutSeconds: 300,
}, async () => {
  const since = new Date(Date.now() - 24 * 3600e3);
  const snap = await db().collectionGroup("alerts")
      .where("createdAt", ">=", TS().fromDate(since)).get();
  const byOwner = new Map();
  for (const d of snap.docs) {
    const owner = d.ref.parent.parent ? d.ref.parent.parent.id : null;
    if (!owner) continue;
    if (!byOwner.has(owner)) byOwner.set(owner, []);
    byOwner.get(owner).push(d.data());
  }
  const dateKey = new Date(Date.now() + 5.5 * 3600e3 - 24 * 3600e3)
      .toISOString().slice(0, 10);
  for (const [owner, list] of byOwner) {
    const counts = {};
    for (const x of list) counts[x.type] = (counts[x.type] || 0) + 1;
    const high = list.filter((x) => x.severity === "high");
    const unacked = high.filter((x) => !x.acknowledged).length;
    await db().doc(`users/${owner}/reports/${dateKey}`).set({
      date: dateKey, total: list.length, high: high.length, unacked, counts,
      top: high.slice(0, 50).map((x) => ({type: x.type, vehicleNo: x.vehicleNo,
        message: x.message, acknowledged: x.acknowledged === true})),
      createdAt: FV().serverTimestamp(),
    });
    const message = `Yesterday: ${high.length} serious alerts ` +
      `(${unacked} not yet handled), ${list.length} events in total.`;
    await db().collection(`users/${owner}/notifications`).add({
      type: "daily_report", message, date: dateKey,
      timestamp: FV().serverTimestamp(), isRead: false,
    });
    try {
      await admin.messaging().send({
        topic: `navgati_${owner}`,
        notification: {title: "NavGati daily report", body: message},
        data: {kind: "navgati_report", date: dateKey},
      });
    } catch (e) {
      logger.warn("report push failed", {owner, err: e.message});
    }
  }
  logger.info("daily reports", {owners: byOwner.size, alerts: snap.size});
});
