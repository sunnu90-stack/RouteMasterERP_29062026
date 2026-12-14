"use strict";

const admin = require("firebase-admin");
const {defineSecret} = require("firebase-functions/params");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {logger} = require("firebase-functions");

admin.initializeApp();

const broadcastAdminUids = defineSecret("BROADCAST_ADMIN_UIDS");
async function updateBroadcastStatus(snapshot, broadcastId, fields) {
  const batch = admin.firestore().batch();
  batch.update(snapshot.ref, fields);
  batch.set(
      admin.firestore().collection("adminNotifications").doc(broadcastId),
      fields,
      {merge: true},
  );
  await batch.commit();
}

exports.sendBroadcastPush = onDocumentCreated({
  document: "broadcasts/{broadcastId}",
  region: "asia-south1",
  retry: true,
  secrets: [broadcastAdminUids],
}, async (event) => {
  const snapshot = event.data;
  if (!snapshot) return;

  const data = snapshot.data();
  // The RouteMaster Admin dashboard sends the push itself and marks the
  // broadcast; don't send it twice.
  if (data.pushStatus) return;
  const allowedUids = new Set(
      broadcastAdminUids.value().split(",").map((uid) => uid.trim()).filter(Boolean),
  );
  const senderUid = typeof data.sentBy === "string" ? data.sentBy : "";

  if (!allowedUids.has(senderUid)) {
    await updateBroadcastStatus(snapshot, event.params.broadcastId, {
      pushStatus: "rejected",
      pushError: "Sender is not authorized to send broadcasts.",
    });
    logger.warn("Rejected broadcast from an unauthorized sender", {
      broadcastId: event.params.broadcastId,
    });
    return;
  }

  const target = typeof data.target === "string" ? data.target : "all_users";
  if (!/^[a-zA-Z0-9-_.~%]{1,900}$/.test(target)) {
    await updateBroadcastStatus(snapshot, event.params.broadcastId, {
      pushStatus: "rejected",
      pushError: "Invalid FCM topic.",
    });
    return;
  }

  const title = typeof data.title === "string" ? data.title.trim() : "";
  const body = typeof data.body === "string" ? data.body.trim() : "";
  if (!title || title.length > 200 || body.length > 2000) {
    await updateBroadcastStatus(snapshot, event.params.broadcastId, {
      pushStatus: "rejected",
      pushError: "Notification title or message is invalid.",
    });
    return;
  }

  try {
    const messageId = await admin.messaging().send({
      topic: target,
      notification: {title, body},
      data: {broadcastId: event.params.broadcastId},
      android: {
        priority: "high",
        notification: {
          channelId: "route_master_notifications",
          color: "#0F766E",
          icon: "ic_notification",
        },
      },
      apns: {
        payload: {
          aps: {sound: "default"},
        },
      },
    });
    await updateBroadcastStatus(snapshot, event.params.broadcastId, {
      pushStatus: "sent",
      pushMessageId: messageId,
      pushSentAt: admin.firestore.FieldValue.serverTimestamp(),
      pushError: admin.firestore.FieldValue.delete(),
    });
    logger.info("Broadcast push sent", {
      broadcastId: event.params.broadcastId,
      target,
      messageId,
    });
  } catch (error) {
    await updateBroadcastStatus(snapshot, event.params.broadcastId, {
      pushStatus: "failed",
      pushError: typeof error.code === "string" ? error.code : "send-failed",
    });
    logger.error("Broadcast push failed", {
      broadcastId: event.params.broadcastId,
      error,
    });
    throw error;
  }
});

// ══════════════════════════════════════════════════════════════════
// 17 — AI SERVER: keeps AI provider keys off users' phones.
// The app sends {url, body}; we check the user is signed in, allow only
// known AI services, add the key and forward the request.
// ══════════════════════════════════════════════════════════════════
const {onRequest} = require("firebase-functions/v2/https");
const geminiKey = defineSecret("GEMINI_API_KEY");
const groqKey = defineSecret("GROQ_API_KEY");
const sarvamKey = defineSecret("SARVAM_API_KEY");
const openRouterKey = defineSecret("OPENROUTER_API_KEY");
const DAILY_AI_CAP = 300; // AI requests per user per day

const AI_TARGETS = [
  {
    match: /^https:\/\/generativelanguage\.googleapis\.com\/v1beta\/models\/[a-z0-9.-]+:generateContent$/,
    secret: geminiKey,
    headers: (k) => ({"x-goog-api-key": k}),
  },
  {
    match: /^https:\/\/api\.groq\.com\/openai\/v1\/chat\/completions$/,
    secret: groqKey,
    headers: (k) => ({"Authorization": `Bearer ${k}`}),
  },
  {
    match: /^https:\/\/api\.sarvam\.ai\/v1\/chat\/completions$/,
    secret: sarvamKey,
    headers: (k) => ({"api-subscription-key": k, "Authorization": `Bearer ${k}`}),
  },
  {
    match: /^https:\/\/openrouter\.ai\/api\/v1\/chat\/completions$/,
    secret: openRouterKey,
    headers: (k) => ({
      "Authorization": `Bearer ${k}`,
      "HTTP-Referer": "https://routemaster.app",
      "X-Title": "RouteMaster ERP",
    }),
  },
];

exports.aiProxy = onRequest({
  region: "asia-south1",
  secrets: [geminiKey, groqKey, sarvamKey, openRouterKey],
  timeoutSeconds: 60,
  memory: "256MiB",
  maxInstances: 10,
  invoker: "public",
}, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).send("POST only");
    return;
  }
  // 1. Caller must be a signed-in NavGati user.
  const auth = req.get("Authorization") || "";
  const idToken = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  let uid = "";
  try {
    uid = (await admin.auth().verifyIdToken(idToken)).uid;
  } catch (e) {
    res.status(401).send("Sign in required");
    return;
  }
  // 2. Only known AI services.
  const {url, body} = req.body || {};
  if (typeof url !== "string" || typeof body !== "string") {
    res.status(400).send("Bad request");
    return;
  }
  const target = AI_TARGETS.find((t) => t.match.test(url));
  if (!target) {
    res.status(400).send("AI service not allowed");
    return;
  }
  const key = (target.secret.value() || "").trim();
  if (!key || key === "none") {
    res.status(501).send("AI service not configured on server");
    return;
  }
  // 3. Daily cap per user.
  const db = admin.firestore();
  const day = new Date().toISOString().slice(0, 10);
  const usageRef = db.collection("aiUsage").doc(`${uid}_${day}`);
  const count = await db.runTransaction(async (tx) => {
    const snap = await tx.get(usageRef);
    const next = (snap.exists ? (snap.get("count") || 0) : 0) + 1;
    tx.set(usageRef, {
      uid, day, count: next,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
    return next;
  });
  if (count > DAILY_AI_CAP) {
    res.status(429).send("Daily AI limit reached");
    return;
  }
  // 4. Forward to the AI service with the server-held key.
  try {
    const upstream = await fetch(url, {
      method: "POST",
      headers: {"Content-Type": "application/json", ...target.headers(key)},
      body,
      signal: AbortSignal.timeout(50000),
    });
    const text = await upstream.text();
    res.status(upstream.status).type("application/json").send(text);
  } catch (e) {
    logger.error("aiProxy upstream error", e);
    res.status(502).send("AI service unreachable");
  }
});

// ══════════════════════════════════════════════════════════════════
// 6 — ACCOUNT ERASURE: runs automatically when a user deletes their
// account in the app. Removes what the app can't remove itself and
// records the erasure in /auditLog.
// ══════════════════════════════════════════════════════════════════
const functionsV1 = require("firebase-functions/v1");

async function deleteWhere(db, collection, field, uid) {
  const snap = await db.collection(collection).where(field, "==", uid).get();
  for (let i = 0; i < snap.docs.length; i += 400) {
    const batch = db.batch();
    snap.docs.slice(i, i + 400).forEach((d) => batch.delete(d.ref));
    await batch.commit();
  }
  return snap.size;
}

exports.cleanupDeletedAccount = functionsV1
    .region("asia-south1")
    .auth.user()
    .onDelete(async (user) => {
      const uid = user.uid;
      const db = admin.firestore();
      const done = {};
      // Everything under users/{uid} (ledgers, fleet, drivers, consents…)
      await db.recursiveDelete(db.collection("users").doc(uid));
      done.userData = "deleted";
      done.driverLinks = await deleteWhere(db, "publicDrivers", "fleetOwnerUid", uid);
      done.partyTrust = await deleteWhere(db, "partyTrust", "uid", uid);
      done.liveLocations = await deleteWhere(db, "live_locations", "sharerUid", uid);
      done.verifications = await deleteWhere(db, "verifications", "uid", uid);
      done.verifySessions = await deleteWhere(db, "verifySessions", "uid", uid);
      // Record the erasure in the console's DPDP data-request register.
      const nowTs = admin.firestore.Timestamp.now();
      await db.collection("dataRequests").add({type: "deletion", channel: "in_app",
        requesterContact: user.phoneNumber || user.email || uid, accountUid: uid, identityVerified: true,
        notes: "Account deleted (from the app or by NavGati staff).", outcome: "Account and personal data deleted",
        status: "completed", receivedAt: nowTs, dueAt: nowTs, completedAt: nowTs, closedAt: nowTs,
        createdAt: nowTs, updatedAt: nowTs, createdBy: "system"});
      // Open (not yet booked) loads on the load board.
      const loads = await db.collection("marketLoads").where("postedBy", "==", uid).get();
      let openLoads = 0;
      for (const d of loads.docs) {
        if ((d.get("status") || 0) === 0) {
          await d.ref.delete();
          openLoads++;
        }
      }
      done.openLoads = openLoads;
      // Complaints filed by this user: keep the complaint, remove who filed it.
      const complaints = await db.collection("complaints").where("reporterUid", "==", uid).get();
      for (const d of complaints.docs) {
        await d.ref.update({reporterUid: "deleted-user", reporterName: "Deleted user"});
      }
      done.complaintsAnonymised = complaints.size;
      // KredX finance records are kept (financial retention) but flagged.
      // TODO(launch): confirm KredX record retention with your lawyer.
      const kredx = await db.collection("kredxApplications").where("uid", "==", uid).get();
      for (const d of kredx.docs) {
        await d.ref.update({accountDeleted: true});
      }
      done.kredxFlagged = kredx.size;
      // Uploaded files (encrypted KYC documents).
      try {
        await admin.storage().bucket().deleteFiles({prefix: `${uid}/`});
        done.files = "deleted";
      } catch (e) {
        done.files = "none or error";
      }
      await db.collection("auditLog").add({
        action: "account_erased",
        byUid: "system",
        details: {targetUid: uid, ...done},
        at: admin.firestore.FieldValue.serverTimestamp(),
      });
      logger.info("Account erased", {uid, ...done});
    });

// ══════════════════════════════════════════════════════════════════
// DPDP retention: delete old data automatically every night (2:30 AM IST)
// Periods match the Privacy Policy, section 7. Change them only together.
// ══════════════════════════════════════════════════════════════════
const {onSchedule: onRetentionSchedule} = require("firebase-functions/v2/scheduler");

const RETENTION_DAYS = {
  liveLocations: 90,
  loadEvents: 180,
  notifications: 180,
  alerts: 180,
  aiUsage: 90,
  auditLog: 3 * 365,
};

async function purgeOlderThan(query) {
  let total = 0;
  for (;;) {
    const snap = await query.limit(400).get();
    if (snap.empty) break;
    const batch = admin.firestore().batch();
    snap.docs.forEach((d) => batch.delete(d.ref));
    await batch.commit();
    total += snap.size;
    // Stop after 20,000 per run; the rest is picked up the next night.
    if (snap.size < 400 || total >= 20000) break;
  }
  return total;
}

exports.dailyRetentionCleanup = onRetentionSchedule({
  schedule: "30 2 * * *",
  timeZone: "Asia/Kolkata",
  region: "asia-south1",
  timeoutSeconds: 540,
  memory: "512MiB",
}, async () => {
  const db = admin.firestore();
  const before = (days) =>
    admin.firestore.Timestamp.fromMillis(Date.now() - days * 24 * 3600e3);
  const jobs = {
    liveLocations: db.collection("live_locations")
        .where("updatedAt", "<", before(RETENTION_DAYS.liveLocations)),
    loadEvents: db.collection("loadEvents")
        .where("timestamp", "<", before(RETENTION_DAYS.loadEvents)),
    notifications: db.collectionGroup("notifications")
        .where("timestamp", "<", before(RETENTION_DAYS.notifications)),
    alerts: db.collectionGroup("alerts")
        .where("createdAt", "<", before(RETENTION_DAYS.alerts)),
    aiUsage: db.collection("aiUsage")
        .where("updatedAt", "<", before(RETENTION_DAYS.aiUsage)),
    auditLog: db.collection("auditLog")
        .where("at", "<", before(RETENTION_DAYS.auditLog)),
    // Surepass: unfinished Aadhaar OTP requests, daily OTP counters and
    // reused results older than 180 days.
    verifySessions: db.collection("verifySessions")
        .where("createdAtMs", "<", Date.now() - 24 * 3600e3),
    verifyRate: db.collection("verifyRate")
        .where("at", "<", before(3)),
    verifyCache: db.collection("verifyCache")
        .where("expiresAtMs", "<", Date.now()),
    // Console sign-in codes, load-burst counters, renewal reminder marks.
    staffCodes: db.collection("staffCodes")
        .where("expiresAtMs", "<", Date.now() - 24 * 3600e3),
    loadRate: db.collection("loadRate")
        .where("at", "<", before(2)),
    renewalNotices: db.collection("renewalNotices")
        .where("at", "<", before(60)),
    // Bhashini live translations re-used for 90 days.
    translationCache: db.collection("translationCache")
        .where("at", "<", before(90)),
  };
  const done = {};
  for (const [name, query] of Object.entries(jobs)) {
    try {
      done[name] = await purgeOlderThan(query);
    } catch (e) {
      done[name] = "error";
      logger.error("Retention clean-up failed", {name, error: String(e)});
    }
  }
  // Plan renewal reminders (7 days, 1 day) and moving ended plans to Free.
  try {
    const rn = await runRenewals();
    done.renewalReminders = rn.reminded;
    done.plansEnded = rn.expired;
  } catch (e) {
    done.renewalReminders = "error";
    logger.error("Renewals failed", {error: String(e)});
  }
  // Vehicle document expiry reminders (30, 15, 7, 1 days before, on the
  // day, and once after). Part of this nightly run, no extra scheduler.
  try {
    const ex = await runDocExpiryReminders();
    done.docReminders = ex.sent;
    done.docVehiclesScanned = ex.scanned;
  } catch (e) {
    done.docReminders = "error";
    logger.error("Document reminders failed", {error: String(e)});
  }
  await db.collection("auditLog").add({
    action: "retention_cleanup",
    byUid: "system",
    details: done,
    at: admin.firestore.FieldValue.serverTimestamp(),
  });
  logger.info("Retention clean-up done", done);
});

// ══════════════════════════════════════════════════════════════════
// Surepass document checks (RC, licence, GSTIN, PAN, bank, Aadhaar OTP)
// The engine is in surepass.js (same file as the RouteMaster Admin repo's
// lib/surepass.js). Key: secret SUREPASS_TOKEN ("NOT_SET" = off).
// Monthly cap, 180-day reuse and format checks are enforced in the engine.
// No schedulers: everything runs only when a record changes or a user asks.
// ══════════════════════════════════════════════════════════════════
const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {createVerifier, subjectsFor, VerifyError} = require("./surepass");

const surepassToken = defineSecret("SUREPASS_TOKEN");
let verifierInstance = null;
function verifier() {
  if (!verifierInstance) {
    verifierInstance = createVerifier({
      db: admin.firestore(),
      FieldValue: admin.firestore.FieldValue,
      getToken: () => surepassToken.value(),
    });
  }
  return verifierInstance;
}
const VERIFY_OPTS = {region: "asia-south1", secrets: [surepassToken], maxInstances: 2,
  memory: "256MiB", timeoutSeconds: 120};

// Never keep a full Aadhaar number in a driver record (only last 4).
function maskedDriverDocs(data) {
  const docs = Array.isArray(data.documents) ? data.documents : [];
  let changed = false;
  const next = docs.map((d) => {
    const n = String((d && d.docNumber) || "").replace(/\D/g, "");
    if (d && d.type === "aadhaar" && n.length > 4) {
      changed = true;
      return {...d, docNumber: n.slice(-4)};
    }
    return d;
  });
  const flat = data.docs && data.docs.aadhaar && String(data.docs.aadhaar.docNumber || "").replace(/\D/g, "");
  const update = {};
  if (changed) update.documents = next;
  if (flat && flat.length > 4) update["docs.aadhaar.docNumber"] = flat.slice(-4);
  return Object.keys(update).length ? update : null;
}

// Check the numbers that are new or changed in this write.
async function autoVerify(kind, uid, id, before, after) {
  const db = admin.firestore();
  const ctx = {uid, id, companyName: ""};
  if (!after) {
    // Record deleted: drop its check results too (DPDP).
    for (const s of subjectsFor(kind, before, ctx)) {
      await db.collection("verifications").doc(`${s.type}__${uid}__${s.subjectId}`).delete().catch(() => {});
    }
    return;
  }
  const old = new Set(subjectsFor(kind, before, ctx).map((s) => s.sig));
  let todo = subjectsFor(kind, after, ctx).filter((s) => !old.has(s.sig));
  if (!todo.length) return;
  const v = verifier();
  const settings = await v.settings();
  todo = todo.filter((s) => settings.auto[s.type]);
  if (!todo.length || settings.paused) return;
  if (kind === "vehicle") {
    const u = await db.collection("users").doc(uid).get();
    const company = u.exists ? u.get("companyName") || "" : "";
    todo = subjectsFor(kind, after, {uid, id, companyName: company}).filter((s) => todo.some((t) => t.sig === s.sig));
  }
  for (const s of todo) {
    const out = await v.verifySubject({...s, uid, source: "auto", by: "system"});
    logger.info("Auto document check", {type: s.type, uid, subjectId: s.subjectId, status: out.status});
  }
}

exports.autoVerifyVehicle = onDocumentWritten({document: "users/{uid}/fleet/{vid}", ...VERIFY_OPTS},
    async (event) => {
      const before = event.data.before.data();
      const after = event.data.after.data();
      if (after && after.number && (!before || before.number !== after.number)) {
        await fraudGroup("fleet", "number", after.number, event.params.uid, "duplicate_vehicle",
            `Vehicle ${String(after.number).toUpperCase()}`).catch((e) => logger.warn("fraud check", {e: String(e)}));
      }
      await autoVerify("vehicle", event.params.uid, event.params.vid, before, after);
    });

exports.autoVerifyDriver = onDocumentWritten({document: "users/{uid}/drivers/{did}", ...VERIFY_OPTS},
    async (event) => {
      const after = event.data.after.data();
      if (after) {
        const fix = maskedDriverDocs(after);
        if (fix) await event.data.after.ref.update(fix);
      }
      const before = event.data.before.data();
      if (after && after.dlNum && (!before || before.dlNum !== after.dlNum)) {
        await fraudGroup("drivers", "dlNum", after.dlNum, event.params.uid, "duplicate_licence",
            `Licence ••••${String(after.dlNum).slice(-4)}`).catch((e) => logger.warn("fraud check", {e: String(e)}));
      }
      await autoVerify("driver", event.params.uid, event.params.did, before, after);
      if (after) await maybeBadge(event.params.uid, event.params.did).catch(() => {});
    });

exports.autoVerifyProfile = onDocumentWritten({document: "users/{uid}", ...VERIFY_OPTS},
    async (event) => {
      const after = event.data.after.data();
      if (!after) return; // account deletion clean-up handles results
      await fraudProfile(event.params.uid, event.data.before.data(), after)
          .catch((e) => logger.warn("fraud check", {e: String(e)}));
      await autoVerify("profile", event.params.uid, "profile", event.data.before.data(), after);
    });

exports.autoVerifyParty = onDocumentWritten({document: "partyTrust/{pid}", ...VERIFY_OPTS},
    async (event) => {
      const d = event.data.after.data() || event.data.before.data() || {};
      await autoVerify("party", d.uid || "global", event.params.pid,
          event.data.before.data(), event.data.after.data());
    });

// Which company the caller belongs to (owner, or staff of an owner).
function ownerOf(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in again.");
  const t = request.auth.token || {};
  return typeof t.ownerUid === "string" && t.ownerUid ? t.ownerUid : request.auth.uid;
}
function asHttps(e) {
  if (e instanceof HttpsError) return e;
  if (e instanceof VerifyError) {
    const map = {invalid: "invalid-argument", needs_info: "invalid-argument", rate: "resource-exhausted",
      cap_reached: "resource-exhausted", not_connected: "unavailable", paused: "unavailable"};
    return new HttpsError(map[e.code] || "internal", e.message);
  }
  logger.error("Verification error", {error: String(e)});
  return new HttpsError("internal", "Verification failed. Please try again.");
}

// Aadhaar step 1: send an OTP to the holder's Aadhaar-linked phone.
exports.verifyAadhaarStart = onCall(VERIFY_OPTS, async (request) => {
  const uid = ownerOf(request);
  const subjectId = String((request.data || {}).subjectId || "");
  const m = subjectId.match(/^driver_([A-Za-z0-9_-]{1,100})$/);
  if (!m) throw new HttpsError("invalid-argument", "Choose a driver.");
  if ((request.data || {}).consent !== true) {
    throw new HttpsError("failed-precondition", "The driver's consent is needed.");
  }
  const d = await admin.firestore().collection("users").doc(uid).collection("drivers").doc(m[1]).get();
  if (!d.exists) throw new HttpsError("not-found", "Driver not found.");
  try {
    return await verifier().aadhaarStart({uid, subjectId, label: d.get("name") || "Driver",
      expectedName: d.get("name") || "", number: (request.data || {}).number});
  } catch (e) {
    throw asHttps(e);
  }
});

// Aadhaar step 2: the 6-digit OTP the holder received.
exports.verifyAadhaarSubmit = onCall(VERIFY_OPTS, async (request) => {
  const uid = ownerOf(request);
  try {
    const out = await verifier().aadhaarSubmit({uid, sessionId: (request.data || {}).sessionId,
      otp: (request.data || {}).otp, by: request.auth.uid});
    await admin.firestore().collection("auditLog").add({action: "aadhaar_verified", byUid: request.auth.uid,
      details: {ownerUid: uid, status: out.status, last4: out.last4},
      at: admin.firestore.FieldValue.serverTimestamp()});
    const did = String(out.id || "").split("__driver_")[1];
    if (did) out.badge = await maybeBadge(uid, did).catch(() => false);
    return out;
  } catch (e) {
    throw asHttps(e);
  }
});

// (verifyLookup removed: the in-app admin screen is retired; lookups are in the console.)

// ══════════════════════════════════════════════════════════════════
// RouteMaster Admin v4 links: plan upgrade requests, promo & referral
// codes, grievances & data requests from the app, renewal reminders,
// automatic driver verified badge, fraud / duplicate alerts and
// new-poster load approval. No new schedulers: renewals run inside the
// existing nightly clean-up; everything else runs when data changes.
// ══════════════════════════════════════════════════════════════════
const {onDocumentWritten: onWritten} = require("firebase-functions/v2/firestore");
const crypto = require("crypto");

const LINK_OPTS = {region: "asia-south1", maxInstances: 2, memory: "256MiB"};
const TIER_PRICES = [0, 799, 4999, 9999];
const TIER_NAMES = ["Free", "Pro", "Business", "Enterprise"];
const ADD_ON_PRICES = {pdf_export: 199, live_gps: 299, kredx: 999, route_calc: 149,
  priority_support: 149, branding: 249};
const EXTRA_USER_PRICE = 149;
const EXTRA_VEHICLE_BLOCK_PRICE = 99;

// Plan dates: "2027-03-31" (console) or "31/3/2027" (older app).
function planDate(v) {
  const s = String(v || "").trim();
  let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
  if (m) return `${m[1]}-${m[2].padStart(2, "0")}-${m[3].padStart(2, "0")}`;
  m = s.match(/^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/);
  if (m) return `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}`;
  return "";
}
const todayIst = () => new Date(Date.now() + 5.5 * 3600e3).toISOString().slice(0, 10);
function plusDays(n, from) {
  const base = from ? Date.parse(from + "T12:00:00+05:30") : Date.now() + 5.5 * 3600e3;
  return new Date(base + n * 864e5).toISOString().slice(0, 10);
}
function daysUntil(iso) {
  if (!iso) return null;
  const end = Date.parse(iso + "T23:59:59+05:30");
  return Number.isNaN(end) ? null : Math.floor((end - Date.now()) / 864e5);
}

// In-app message (users/{uid}/notifications) + push to the phones the app
// registered in users/{uid}.fcmTokens.
async function notifyUser(uid, title, body, type) {
  const db = admin.firestore();
  await db.collection("users").doc(uid).collection("notifications").add({type, title, body,
    message: body ? `${title}: ${body}` : title, timestamp: admin.firestore.FieldValue.serverTimestamp(), isRead: false});
  const u = await db.collection("users").doc(uid).get();
  const tokens = (u.exists && Array.isArray(u.get("fcmTokens")) ? u.get("fcmTokens") : []).filter((t) => typeof t === "string" && t.length > 20);
  if (!tokens.length) return;
  try {
    const r = await admin.messaging().sendEachForMulticast({tokens, notification: {title, body: body || ""},
      data: {type: String(type)}, android: {priority: "high"}});
    const dead = r.responses.map((x, i) => (!x.success && x.error &&
      /not-registered|invalid-registration/.test(x.error.code || "") ? tokens[i] : null)).filter(Boolean);
    if (dead.length) await u.ref.update({fcmTokens: admin.firestore.FieldValue.arrayRemove(...dead)});
  } catch (e) {
    logger.warn("Push failed", {uid, error: String(e)});
  }
}

// The account the caller acts for. Plans and codes: owners only.
function ownerOnly(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in again.");
  const t = request.auth.token || {};
  if (t.ownerUid && t.ownerUid !== request.auth.uid) {
    throw new HttpsError("permission-denied", "Only the company owner can do this.");
  }
  return request.auth.uid;
}

// Add free days of a plan (referrals, free-trial codes). Longer plans win.
async function grantDays(uid, tier, days, reason) {
  const ref = admin.firestore().collection("users").doc(uid);
  return admin.firestore().runTransaction(async (tx) => {
    const s = await tx.get(ref);
    const sub = (s.exists && s.get("subscription")) || {};
    const end = planDate(sub.expiryDate);
    const active = (sub.tier || 0) > 0 && end && daysUntil(end) >= 0;
    let next;
    if (active && (sub.tier || 0) >= tier) next = {tier: sub.tier, expiryDate: plusDays(days, end)};
    else next = {tier, expiryDate: plusDays(days)};
    tx.set(ref, {subscription: next, updatedAt: admin.firestore.FieldValue.serverTimestamp()}, {merge: true});
    tx.set(admin.firestore().collection("auditLog").doc(), {action: "plan_days_granted", byUid: "system",
      details: {uid, tier: TIER_NAMES[next.tier], expiryDate: next.expiryDate, days, reason},
      at: admin.firestore.FieldValue.serverTimestamp()});
    return next;
  });
}

async function checkPromo(code) {
  const snap = await admin.firestore().collection("promoCodes").doc(code).get();
  if (!snap.exists || snap.get("active") === false) throw new HttpsError("not-found", "That code isn't valid.");
  const x = snap.data();
  if (x.expiresAt && planDate(x.expiresAt) < todayIst()) throw new HttpsError("failed-precondition", "That code has expired.");
  if (x.maxUses && (x.used || 0) >= x.maxUses) throw new HttpsError("resource-exhausted", "That code has been used up.");
  return x;
}

// ── Plan upgrade request (pay by UPI; staff approve in the console) ──
exports.requestUpgrade = onCall(LINK_OPTS, async (request) => {
  const uid = ownerOnly(request);
  const b = request.data || {};
  const tier = Number.parseInt(b.tier, 10);
  if (!(tier >= 0 && tier <= 3)) throw new HttpsError("invalid-argument", "Choose a plan.");
  const addOns = [...new Set((Array.isArray(b.addOns) ? b.addOns : []).filter((a) => ADD_ON_PRICES[a]))];
  const extraUsers = Math.max(0, Math.min(500, Number.parseInt(b.extraUsers, 10) || 0));
  const extraVehicleBlocks = Math.max(0, Math.min(500, Number.parseInt(b.extraVehicleBlocks, 10) || 0));
  const months = Math.max(1, Math.min(12, Number.parseInt(b.months, 10) || 1));
  const monthly = TIER_PRICES[tier] + addOns.reduce((a, k) => a + ADD_ON_PRICES[k], 0) +
    extraUsers * EXTRA_USER_PRICE + extraVehicleBlocks * EXTRA_VEHICLE_BLOCK_PRICE;
  const listPrice = monthly * months;
  if (listPrice <= 0) throw new HttpsError("invalid-argument", "Nothing to pay for. The Free plan needs no request.");
  let discount = 0;
  let promoCode = "";
  if (b.promoCode) {
    promoCode = String(b.promoCode).toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 20);
    const p = await checkPromo(promoCode);
    if (p.kind !== "discount") throw new HttpsError("invalid-argument", "This code is a free-trial code. Use 'Apply code' instead.");
    discount = Math.round(listPrice * (p.percent || 0) / 100);
  }
  const db = admin.firestore();
  const u = await db.collection("users").doc(uid).get();
  const sub = (u.exists && u.get("subscription")) || {};
  // One open request per company: replace any earlier one.
  const open = await db.collection("upgradeRequests").where("uid", "==", uid).where("status", "==", "pending").get();
  for (const d of open.docs) await d.ref.update({status: "cancelled", cancelledAtMs: Date.now()});
  const ref = await db.collection("upgradeRequests").add({uid, companyName: (u.exists && u.get("companyName")) || "",
    phone: (u.exists && u.get("phone")) || "", currentTier: sub.tier || 0, requestedTier: tier, addOns,
    extraUsers, extraVehicleBlocks, months, listPrice, discount, amount: listPrice - discount, promoCode,
    payerNote: String(b.payerNote || "").slice(0, 200), status: "pending",
    createdAt: admin.firestore.FieldValue.serverTimestamp()});
  return {id: ref.id, listPrice, discount, amount: listPrice - discount, months};
});

// Referral code of this company: "NG" + 6 characters.
async function referralCodeFor(uid) {
  const db = admin.firestore();
  const u = await db.collection("users").doc(uid).get();
  if (u.exists && u.get("referralCode")) return u.get("referralCode");
  const A = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  for (let salt = 0; salt < 20; salt++) {
    const h = crypto.createHash("sha256").update(uid + ":" + salt).digest();
    const code = "NG" + Array.from(h.subarray(0, 6)).map((x) => A[x % A.length]).join("");
    const ref = db.collection("referralCodes").doc(code);
    const ok = await db.runTransaction(async (tx) => {
      const s = await tx.get(ref);
      if (s.exists && s.get("uid") !== uid) return false;
      tx.set(ref, {uid, createdAt: admin.firestore.FieldValue.serverTimestamp()});
      return true;
    });
    if (ok) {
      await db.collection("users").doc(uid).set({referralCode: code}, {merge: true});
      return code;
    }
  }
  throw new HttpsError("internal", "Couldn't create a referral code. Please try again.");
}

exports.myReferralCode = onCall(LINK_OPTS, async (request) => {
  const uid = ownerOnly(request);
  const s = await admin.firestore().collection("promoSettings").doc("referral").get();
  if (!s.exists || s.get("enabled") !== true) return {enabled: false};
  return {enabled: true, code: await referralCodeFor(uid), rewardDays: s.get("rewardDays") || 30,
    rewardTier: TIER_NAMES[s.get("rewardTier") || 1]};
});

// A code typed on the plan screen: free trial, discount, or a friend's
// referral code.
exports.redeemCode = onCall(LINK_OPTS, async (request) => {
  const uid = ownerOnly(request);
  const code = String((request.data || {}).code || "").toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 20);
  if (code.length < 4) throw new HttpsError("invalid-argument", "Type the code.");
  const db = admin.firestore();
  if (/^NG[A-Z0-9]{6}$/.test(code)) {
    const settings = await db.collection("promoSettings").doc("referral").get();
    const st = settings.exists ? settings.data() : {};
    if (st.enabled !== true) throw new HttpsError("failed-precondition", "Referral codes aren't active right now.");
    const owner = await db.collection("referralCodes").doc(code).get();
    if (!owner.exists) throw new HttpsError("not-found", "That referral code isn't valid.");
    const referrer = owner.get("uid");
    if (referrer === uid) throw new HttpsError("invalid-argument", "You can't use your own code.");
    const me = await admin.auth().getUser(uid);
    if (Date.now() - Date.parse(me.metadata.creationTime) > 30 * 864e5) {
      throw new HttpsError("failed-precondition", "Referral codes work only in your first 30 days.");
    }
    const recRef = db.collection("referrals").doc(uid);
    const created = await db.runTransaction(async (tx) => {
      if ((await tx.get(recRef)).exists) return false;
      tx.set(recRef, {referrerUid: referrer, newUid: uid, code, rewarded: false,
        at: admin.firestore.FieldValue.serverTimestamp()});
      return true;
    });
    if (!created) throw new HttpsError("already-exists", "You've already used a referral code.");
    const tier = st.rewardTier || 1;
    const mine = st.newUserDays ? await grantDays(uid, tier, st.newUserDays, "referral_new_user") : null;
    await grantDays(referrer, tier, st.rewardDays || 30, "referral_referrer");
    const [a, bb] = await Promise.all([db.collection("users").doc(referrer).get(), db.collection("users").doc(uid).get()]);
    await recRef.update({rewarded: true, referrerName: a.get("companyName") || "", newName: bb.get("companyName") || ""});
    await notifyUser(referrer, "Thanks for referring NavGati!", `${st.rewardDays || 30} days of ${TIER_NAMES[tier]} added to your plan.`, "referral_reward");
    return {kind: "referral", message: mine ? `${st.newUserDays} days of ${TIER_NAMES[tier]} added.` : "Referral recorded. Thank you!",
      subscription: mine};
  }
  const p = await checkPromo(code);
  if (p.kind === "discount") return {kind: "discount", percent: p.percent, message: `${p.percent}% off will be applied to your plan request.`};
  const useRef = db.collection("promoRedemptions").doc(`${code}_${uid}`);
  const fresh = await db.runTransaction(async (tx) => {
    if ((await tx.get(useRef)).exists) return false;
    tx.set(useRef, {code, uid, at: admin.firestore.FieldValue.serverTimestamp()});
    tx.update(db.collection("promoCodes").doc(code), {used: admin.firestore.FieldValue.increment(1)});
    return true;
  });
  if (!fresh) throw new HttpsError("already-exists", "You've already used this code.");
  const next = await grantDays(uid, p.trialTier || 1, p.trialDays || 7, "promo_" + code);
  return {kind: "trial", subscription: next, message: `${TIER_NAMES[next.tier]} is active until ${next.expiryDate}.`};
});

// ── Grievances & data requests straight into the console registers ──
exports.submitGrievance = onCall(LINK_OPTS, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in again.");
  const b = request.data || {};
  const subject = String(b.subject || "").trim().slice(0, 200);
  const details = String(b.details || "").trim().slice(0, 3000);
  if (!subject || !details) throw new HttpsError("invalid-argument", "Please write a subject and the details.");
  const t = request.auth.token || {};
  const now = admin.firestore.Timestamp.now();
  const ref = await admin.firestore().collection("grievances").add({subject, details,
    contact: String(b.contact || t.phone_number || t.email || "").slice(0, 160), accountUid: t.ownerUid || request.auth.uid,
    byUid: request.auth.uid, channel: "in_app", response: "", status: "received", receivedAt: now,
    createdAt: now, updatedAt: now, createdBy: "app"});
  return {id: ref.id, ackBy: new Date(now.toMillis() + 864e5).toISOString(),
    resolveBy: new Date(now.toMillis() + 15 * 864e5).toISOString()};
});

exports.logDataRequest = onCall(LINK_OPTS, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in again.");
  const b = request.data || {};
  const type = ["access", "correction", "withdraw_consent", "nominate", "other"].includes(b.type) ? b.type : "other";
  const t = request.auth.token || {};
  const now = admin.firestore.Timestamp.now();
  // A data copy is made inside the app straight away, so it's logged as done.
  const done = type === "access";
  const ref = await admin.firestore().collection("dataRequests").add({type, channel: "in_app",
    requesterContact: String(t.phone_number || t.email || request.auth.uid).slice(0, 160),
    accountUid: t.ownerUid || request.auth.uid, identityVerified: true,
    notes: String(b.notes || "").slice(0, 2000), outcome: done ? "Copy generated in the app" : "",
    status: done ? "completed" : "received", receivedAt: now,
    dueAt: admin.firestore.Timestamp.fromMillis(now.toMillis() + 30 * 864e5),
    ...(done ? {completedAt: now, closedAt: now} : {}), createdAt: now, updatedAt: now, createdBy: "app"});
  return {id: ref.id};
});

// ── Plan renewals (called from the nightly clean-up job) ──
// ── Vehicle document expiry reminders ─────────────────────────
// Reads users/*/fleet (Fleet tab › each vehicle's Compliance Vault). One
// message per company per night, listing every document that has just
// entered a reminder band. Marks in renewalNotices (purged after 60 days)
// stop the same band being sent twice.
function docBand(days) {
  if (days === null || days > 30 || days < -30) return null;
  if (days < 0) return "expired";
  if (days === 0) return "today";
  if (days <= 1) return "1";
  if (days <= 7) return "7";
  if (days <= 15) return "15";
  return "30";
}
function docLine(number, name, days, date) {
  const when = days < 0 ? `expired ${-days} day${days === -1 ? "" : "s"} ago` :
    days === 0 ? "expires today" : `expires in ${days} day${days === 1 ? "" : "s"}`;
  return `${number} ${name}: ${when} (${date})`;
}
async function runDocExpiryReminders() {
  const db = admin.firestore();
  const snap = await db.collectionGroup("fleet").select("number", "docs").limit(20000).get();
  const byUid = {};
  for (const v of snap.docs) {
    const parts = v.ref.path.split("/");
    if (parts[0] !== "users" || parts.length !== 4) continue;
    const uid = parts[1];
    for (const d of (v.get("docs") || [])) {
      if (!d || d.isUploaded !== true) continue;
      const iso = planDate(d.expiryDate);
      const days = daysUntil(iso);
      const band = docBand(days);
      if (!band) continue;
      const key = crypto.createHash("sha1").update(`${v.id}|${d.name}|${iso}|${band}`).digest("hex").slice(0, 24);
      (byUid[uid] = byUid[uid] || []).push({mark: `doc_${uid}_${key}`, days, line: docLine(String(v.get("number") || "Vehicle").toUpperCase(),
        String(d.name || "Document"), days, d.expiryDate)});
    }
  }
  let sent = 0;
  for (const [uid, items] of Object.entries(byUid)) {
    const marks = await db.getAll(...items.map((i) => db.collection("renewalNotices").doc(i.mark)));
    const fresh = items.filter((_, i) => !marks[i].exists);
    if (!fresh.length) continue;
    fresh.sort((a, b) => a.days - b.days);
    const expired = fresh.filter((i) => i.days < 0).length;
    const title = expired ? `${expired} vehicle document${expired === 1 ? "" : "s"} expired` :
      `${fresh.length} vehicle document${fresh.length === 1 ? "" : "s"} expiring soon`;
    const body = fresh.slice(0, 6).map((i) => i.line).join("\n") + (fresh.length > 6 ? `\n+${fresh.length - 6} more in Fleet` : "");
    await notifyUser(uid, title, body, "doc_expiry");
    const batch = db.batch();
    fresh.forEach((i) => batch.set(db.collection("renewalNotices").doc(i.mark), {uid, kind: "doc_expiry",
      at: admin.firestore.FieldValue.serverTimestamp()}));
    await batch.commit();
    sent += fresh.length;
  }
  return {sent, scanned: snap.size};
}

// ── Challan check from the app (Fleet tab and Fleet Market) ────
// Uses the Surepass challan API when it is switched on in RouteMaster
// Admin › Document checks; otherwise tells the app to open Parivahan.
// Fleet Market buyers never get the seller's full vehicle number.
exports.checkChallan = onCall(VERIFY_OPTS, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in again.");
  const db = admin.firestore();
  const uid = request.auth.uid;
  const owner = (request.auth.token && request.auth.token.ownerUid) || uid;
  const vehicleId = String((request.data && request.data.vehicleId) || "");
  const adId = String((request.data && request.data.adId) || "");
  const safe = /^[A-Za-z0-9_-]{1,160}$/;
  let number = "";
  let own = true;
  if (vehicleId) {
    if (!safe.test(vehicleId)) throw new HttpsError("invalid-argument", "Unknown vehicle.");
    const v = await db.collection("users").doc(owner).collection("fleet").doc(vehicleId).get();
    number = v.exists ? String(v.get("number") || "") : "";
  } else if (adId) {
    if (!safe.test(adId)) throw new HttpsError("invalid-argument", "Unknown ad.");
    const ad = await db.collection("marketAds").doc(adId).get();
    if (!ad.exists) throw new HttpsError("not-found", "This ad no longer exists.");
    if (ad.get("demo") === true) return {available: false, reason: "demo"};
    own = ad.get("sellerUid") === owner;
    const seller = String(ad.get("sellerUid") || "");
    const asset = String(ad.get("assetId") || "");
    if (seller && asset && safe.test(asset)) {
      const v = await db.collection("users").doc(seller).collection("fleet").doc(asset).get();
      number = v.exists ? String(v.get("number") || "") : "";
    }
    if (!number) return {available: false, reason: "no_vehicle"};
  } else {
    throw new HttpsError("invalid-argument", "Pick a vehicle.");
  }
  if (!number) return {available: false, reason: "no_number"};
  const shown = own ? number.toUpperCase() : "";
  // At most 20 challan checks per user per day.
  const dayRef = db.collection("verifyRate").doc(`challan_${uid}_${todayIst()}`);
  await db.runTransaction(async (tx) => {
    const d = await tx.get(dayRef);
    const n = d.exists ? d.get("n") || 0 : 0;
    if (n >= 20) throw new HttpsError("resource-exhausted", "Too many challan checks today. Try tomorrow.");
    tx.set(dayRef, {n: n + 1, uid, at: admin.firestore.FieldValue.serverTimestamp()});
  });
  try {
    const out = await verifier().lookup("challan", {number});
    const s = out.summary || {};
    return {available: true, found: out.found, number: shown, message: out.message || "",
      count: s.count || 0, pendingCount: s.pendingCount || 0, pendingAmount: s.pendingAmount || 0,
      items: s.items || [], checkedAt: out.checkedAt || "", fromCache: !!out.fromCache};
  } catch (e) {
    if (e instanceof VerifyError) {
      if (e.code === "invalid") throw new HttpsError("invalid-argument", e.message);
      return {available: false, reason: e.code, number: shown};
    }
    logger.error("Challan check failed", {error: String(e)});
    return {available: false, reason: "error", number: shown};
  }
});

// ── Bhashini: live translation (+ speech) for the app ───────────
// Keys: secrets BHASHINI_USER_ID and BHASHINI_ULCA_KEY ("NOT_SET" = off).
// Translations are cached in translationCache for 90 days, so the same
// line is paid for / waited on only once. 300 calls per user per day.
const bhashiniUser = defineSecret("BHASHINI_USER_ID");
const bhashiniKey = defineSecret("BHASHINI_ULCA_KEY");
const {createBhashini, BhashiniError, LANGS: BH_LANGS} = require("./bhashini");
let bhashiniInstance = null;
function bhashini() {
  if (!bhashiniInstance) {
    bhashiniInstance = createBhashini({getUserId: () => bhashiniUser.value(), getApiKey: () => bhashiniKey.value()});
  }
  return bhashiniInstance;
}
exports.bhashini = onCall({region: "asia-south1", secrets: [bhashiniUser, bhashiniKey], maxInstances: 3,
  memory: "256MiB", timeoutSeconds: 90}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in again.");
  const db = admin.firestore();
  const b = request.data || {};
  const task = String(b.task || "translate");
  const target = String(b.target || b.lang || "");
  if (!BH_LANGS.includes(target)) throw new HttpsError("invalid-argument", "Language not supported.");
  if (!bhashini().connected()) return {available: false};
  const dayRef = db.collection("verifyRate").doc(`bh_${request.auth.uid}_${todayIst()}`);
  await db.runTransaction(async (tx) => {
    const d = await tx.get(dayRef);
    const n = d.exists ? d.get("n") || 0 : 0;
    if (n >= 300) throw new HttpsError("resource-exhausted", "Too many translations today. Try tomorrow.");
    tx.set(dayRef, {n: n + 1, uid: request.auth.uid, at: admin.firestore.FieldValue.serverTimestamp()});
  });
  try {
    if (task === "translate") {
      const source = BH_LANGS.includes(String(b.source)) ? String(b.source) : "en";
      const texts = (Array.isArray(b.texts) ? b.texts : []).slice(0, 25).map((x) => String(x || "").slice(0, 600));
      const keys = texts.map((x) => crypto.createHash("sha1").update(`${source}>${target}:${x}`).digest("hex"));
      const hits = keys.length ? await db.getAll(...keys.map((k) => db.collection("translationCache").doc(k))) : [];
      const out = hits.map((h) => (h.exists ? h.get("t") : null));
      const miss = out.map((v, i) => (v == null ? i : -1)).filter((i) => i >= 0);
      if (miss.length) {
        const got = await bhashini().translate(miss.map((i) => texts[i]), target, source);
        const batch = db.batch();
        miss.forEach((i, k) => {
          out[i] = got[k];
          batch.set(db.collection("translationCache").doc(keys[i]), {t: got[k], at: admin.firestore.FieldValue.serverTimestamp()});
        });
        await batch.commit();
      }
      return {available: true, texts: out};
    }
    if (task === "tts") return {available: true, audio: await bhashini().tts(String(b.text || ""), target)};
    if (task === "asr") return {available: true, text: await bhashini().asr(String(b.audio || ""), target)};
    throw new HttpsError("invalid-argument", "Unknown task.");
  } catch (e) {
    if (e instanceof HttpsError) throw e;
    if (e instanceof BhashiniError) return {available: false, reason: e.code, message: e.message};
    logger.error("Bhashini failed", {error: String(e)});
    return {available: false, reason: "error"};
  }
});

async function runRenewals() {
  const db = admin.firestore();
  const snap = await db.collection("users").where("subscription.tier", ">", 0).limit(5000).get();
  let reminded = 0;
  let expired = 0;
  for (const d of snap.docs) {
    const sub = d.get("subscription") || {};
    const end = planDate(sub.expiryDate);
    const left = daysUntil(end);
    if (left === null) continue;
    if (left < 0) {
      await d.ref.set({subscription: {tier: 0, addOns: [], extraUsers: 0, extraVehicleBlocks: 0,
        previousTier: sub.tier, endedOn: end}}, {merge: true});
      await db.collection("auditLog").add({action: "plan_expired", byUid: "system",
        details: {uid: d.id, tier: TIER_NAMES[sub.tier], endedOn: end}, at: admin.firestore.FieldValue.serverTimestamp()});
      await notifyUser(d.id, "Your plan has ended", `Your ${TIER_NAMES[sub.tier]} plan ended on ${end}. Renew from Plans to keep its features.`, "plan_expired");
      expired++;
    } else if (left === 7 || left === 1) {
      const mark = db.collection("renewalNotices").doc(`${d.id}_${end}_${left}`);
      if ((await mark.get()).exists) continue;
      await mark.set({uid: d.id, end, left, at: admin.firestore.FieldValue.serverTimestamp()});
      await notifyUser(d.id, left === 1 ? "Your plan ends tomorrow" : "Your plan ends in 7 days",
          `Renew your ${TIER_NAMES[sub.tier]} plan from Plans before ${end} to avoid interruption.`, "plan_renewal");
      reminded++;
    }
  }
  return {reminded, expired};
}

// ── Driver verified badge: licence + Aadhaar both verified ──
async function maybeBadge(uid, driverId) {
  const db = admin.firestore();
  const [dl, aa] = await Promise.all([
    db.collection("verifications").doc(`dl__${uid}__driver_${driverId}`).get(),
    db.collection("verifications").doc(`aadhaar__${uid}__driver_${driverId}`).get()]);
  const ok = (s) => s.exists && (s.get("status") === "verified" ||
    (s.get("review") && s.get("review").decision === "accepted"));
  if (!ok(dl) || !ok(aa)) return false;
  const ref = db.collection("users").doc(uid).collection("drivers").doc(driverId);
  const drv = await ref.get();
  if (!drv.exists || drv.get("isVerifiedBadge") === true) return false;
  await ref.update({isVerifiedBadge: true, badgeSource: "surepass"});
  const rep = {isBlacklisted: drv.get("isBlacklisted") === true, trustPoints: drv.get("trustPoints") ?? 100,
    violationsCount: (drv.get("violations") || []).length, isVerifiedBadge: true,
    updatedAt: admin.firestore.FieldValue.serverTimestamp()};
  for (const raw of [drv.get("phone"), drv.get("dlNum")]) {
    const cleaned = String(raw || "").replace(/[\s-]/g, "").toUpperCase();
    if (!cleaned) continue;
    const normal = /^\+?[0-9]{10,}$/.test(cleaned) ? cleaned.replace(/[^0-9]/g, "").slice(-10) : cleaned;
    await db.collection("driverReputation").doc(crypto.createHash("sha256").update(normal).digest("hex")).set(rep);
  }
  return true;
}

// ── Fraud / duplicate alerts ──
async function raiseAlert(id, {kind, severity, title, detail, uids}) {
  const db = admin.firestore();
  const ref = db.collection("fraudAlerts").doc(id.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 150));
  const names = {};
  const us = await db.getAll(...uids.slice(0, 20).map((u) => db.collection("users").doc(u)));
  us.forEach((u) => (names[u.id] = u.exists ? u.get("companyName") || u.id : u.id));
  await db.runTransaction(async (tx) => {
    const s = await tx.get(ref);
    const prev = s.exists ? s.data() : null;
    const all = [...new Set([...(prev ? prev.uids || [] : []), ...uids])].slice(0, 20);
    const grew = !prev || all.length > (prev.uids || []).length;
    if (prev && !grew) return; // nothing new
    tx.set(ref, {kind, severity, title, detail, uids: all, companies: all.map((u) => names[u] || u),
      status: "open", count: (prev ? prev.count || 1 : 0) + 1, resolution: null,
      createdAt: prev ? prev.createdAt : admin.firestore.FieldValue.serverTimestamp(),
      lastAt: admin.firestore.FieldValue.serverTimestamp()});
  });
}

async function fraudProfile(uid, before, after) {
  const db = admin.firestore();
  const b = before || {};
  const g = String(after.gstin || "").toUpperCase().trim();
  if (g && g !== "UNREGISTERED" && g.length === 15 && g !== String(b.gstin || "").toUpperCase().trim()) {
    const s = await db.collection("users").where("gstin", "==", g).limit(10).get();
    const others = s.docs.map((d) => d.id).filter((x) => x !== uid);
    if (others.length) {
      await raiseAlert("gstin_" + g, {kind: "duplicate_gstin", severity: "high", title: `GSTIN ${g} on ${others.length + 1} accounts`,
        detail: "The same GSTIN was entered by several companies. It can be branches of one business, or someone using another firm's GSTIN.",
        uids: [uid, ...others]});
    }
  }
  const p = String(after.phone || "").replace(/\D/g, "").slice(-10);
  if (p.length === 10 && !/^0+$/.test(p) && p !== String(b.phone || "").replace(/\D/g, "").slice(-10)) {
    const variants = [p, "+91" + p, "+91 " + p, "91" + p, "0" + p];
    const s = await db.collection("users").where("phone", "in", variants).limit(10).get();
    const others = s.docs.map((d) => d.id).filter((x) => x !== uid);
    if (others.length) {
      await raiseAlert("phone_" + p, {kind: "duplicate_phone", severity: "medium", title: `Phone ••••${p.slice(-4)} on ${others.length + 1} accounts`,
        detail: "The same contact phone is on several company profiles.", uids: [uid, ...others]});
    }
  }
}

async function fraudGroup(coll, field, value, uid, kind, label) {
  const v = String(value || "").toUpperCase().replace(/[\s-]/g, "");
  if (v.length < 6) return;
  const s = await admin.firestore().collectionGroup(coll).where(field, "==", value).limit(10).get();
  const owners = [...new Set(s.docs.map((d) => d.ref.path.split("/")[1]))].filter((x) => x && x !== uid);
  if (owners.length) {
    await raiseAlert(`${kind}_${v}`, {kind, severity: kind === "duplicate_vehicle" ? "medium" : "low",
      title: `${label} in ${owners.length + 1} companies`,
      detail: kind === "duplicate_vehicle" ? "The same vehicle is in several fleets. Fine for attached/market vehicles; check if unexpected." :
        "The same driving licence is used by drivers in several companies. Drivers do move between fleets; check if unexpected.",
      uids: [uid, ...owners]});
  }
}

// ── New loads: approval for new posters + burst alerts ──
exports.onMarketLoadWritten = onWritten({document: "marketLoads/{id}", ...LINK_OPTS}, async (event) => {
  const before = event.data.before.data();
  const after = event.data.after.data();
  if (!after) return;
  const db = admin.firestore();
  // An app re-save must not clear a "pending" hold.
  if (before && before.moderation === "pending" && after.moderation === undefined) {
    await event.data.after.ref.update({moderation: "pending"});
    return;
  }
  if (before) return; // only new loads below
  const poster = after.postedByUid || after.postedBy || "";
  if (!poster) return;
  const cfgSnap = await db.collection("appConfig").doc("moderation").get();
  const cfg = {newPosterApproval: false, minApprovedLoads: 3, burstPerHour: 15, ...(cfgSnap.exists ? cfgSnap.data() : {})};
  // Burst counter per poster per hour.
  const hour = new Date().toISOString().slice(0, 13);
  const rateRef = db.collection("loadRate").doc(`${poster}_${hour}`);
  const n = await db.runTransaction(async (tx) => {
    const s = await tx.get(rateRef);
    const c = (s.exists ? s.get("n") || 0 : 0) + 1;
    tx.set(rateRef, {n: c, uid: poster, at: admin.firestore.FieldValue.serverTimestamp()});
    return c;
  });
  if (n === cfg.burstPerHour + 1) {
    await raiseAlert(`burst_${poster}_${hour}`, {kind: "load_burst", severity: "medium",
      title: `${n}+ loads posted within an hour`, detail: `One company posted more than ${cfg.burstPerHour} loads in the hour starting ${hour}:00 UTC.`,
      uids: [poster]});
  }
  // The "KYC verified" badge on a load is true only when Surepass verified
  // the poster's GSTIN (the app used to set it from any GSTIN text).
  const gv = await db.collection("verifications").doc(`gstin__${poster}__profile`).get();
  const kyc = Boolean(gv.exists && (gv.get("status") === "verified" ||
    (gv.get("review") && gv.get("review").decision === "accepted")));
  if (after.isVerifiedPoster !== kyc) await event.data.after.ref.update({isVerifiedPoster: kyc});
  if (!cfg.newPosterApproval || kyc) return;
  const stats = await db.collection("posterStats").doc(poster).get();
  const approved = stats.exists ? stats.get("approved") || 0 : 0;
  if (approved >= cfg.minApprovedLoads) return;
  await event.data.after.ref.update({moderation: "pending", moderationAt: admin.firestore.FieldValue.serverTimestamp(),
    moderationReason: `New poster (${approved} of ${cfg.minApprovedLoads} loads approved so far)`});
});

// ── Driver trip stages (driver app → the owner's trip) ──
// A driver signs in with their own phone; their owner's driver list holds
// that phone (phone10). They may move their own trips on: Dispatched →
// Loaded (photo) → En route → Unloaded (photo). The owner marks Dispatched
// and Delivered. Photos are kept in users/{owner}/tripPhotos.
const DRIVER_STEP = {loading_docs_uploaded: "dispatched", en_route: "loading_docs_uploaded",
  unloading_docs_uploaded: "en_route"};
const STAGE_LABEL = {"": "Created", dispatched: "Dispatched", loading_docs_uploaded: "Loaded",
  en_route: "En route", unloading_docs_uploaded: "Unloaded", completed: "Delivered"};
const ACTIVE_STAGES = ["dispatched", "loading_docs_uploaded", "en_route", "unloading_docs_uploaded"];
const SAFE_ID = /^[A-Za-z0-9_-]{1,128}$/;
const normName = (s) => String(s || "").trim().replace(/\s+/g, " ").toLowerCase();

async function driverLinks(request, ownerUid) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in again.");
  const p10 = String((request.auth.token || {}).phone_number || "").replace(/\D/g, "").slice(-10);
  if (p10.length !== 10) throw new HttpsError("failed-precondition", "Sign in with your mobile number to see your trips.");
  const db = admin.firestore();
  const snap = ownerUid && SAFE_ID.test(ownerUid) ?
    await db.collection("users").doc(ownerUid).collection("drivers").where("phone10", "==", p10).limit(5).get() :
    await db.collectionGroup("drivers").where("phone10", "==", p10).limit(10).get();
  return snap.docs.map((d) => ({ownerUid: d.ref.path.split("/")[1], driverId: d.id,
    name: String(d.get("name") || "").trim()})).filter((x) => x.name);
}

const stageOf = (x) => x.tripPhase || (x.isInTransit ? "dispatched" : "");

exports.driverTrips = onCall(LINK_OPTS, async (request) => {
  const links = await driverLinks(request, String((request.data || {}).ownerUid || ""));
  const db = admin.firestore();
  const trips = [];
  for (const link of links.slice(0, 5)) {
    const [owner, ls] = await Promise.all([db.collection("users").doc(link.ownerUid).get(),
      db.collection("users").doc(link.ownerUid).collection("ledgers").where("isInTransit", "==", true).limit(300).get()]);
    for (const d of ls.docs) {
      const x = d.data();
      if (normName(x.driverName) !== normName(link.name)) continue;
      const phase = stageOf(x);
      if (!ACTIVE_STAGES.includes(phase)) continue;
      trips.push({id: d.id, ownerUid: link.ownerUid, company: (owner.exists && owner.get("companyName")) || "",
        route: x.route || [x.loadingPoint, x.unloadingPoint].filter(Boolean).join(" → "),
        vehicleNo: x.vehicleNo || "", phase, phaseName: STAGE_LABEL[phase] || phase});
    }
  }
  return {trips: trips.slice(0, 20)};
});

exports.driverTripStage = onCall(LINK_OPTS, async (request) => {
  const b = request.data || {};
  const ownerUid = String(b.ownerUid || "");
  const tripId = String(b.tripId || "");
  const stage = String(b.stage || "");
  if (!SAFE_ID.test(ownerUid) || !SAFE_ID.test(tripId)) throw new HttpsError("invalid-argument", "Unknown trip.");
  if (!DRIVER_STEP[stage]) throw new HttpsError("invalid-argument", "Drivers can mark Loaded, En route or Unloaded only.");
  const link = (await driverLinks(request, ownerUid)).find((l) => l.ownerUid === ownerUid);
  if (!link) throw new HttpsError("permission-denied", "You're not on this company's driver list.");
  const photoNeeded = stage !== "en_route";
  const photo = typeof b.photoB64 === "string" ? b.photoB64 : "";
  if (photoNeeded && !(photo.length >= 1000 && photo.length <= 900000 && /^[A-Za-z0-9+/=]+$/.test(photo))) {
    throw new HttpsError("invalid-argument", "Please take a photo for this step.");
  }
  const db = admin.firestore();
  const ref = db.collection("users").doc(ownerUid).collection("ledgers").doc(tripId);
  const now = new Date().toISOString();
  const trip = await db.runTransaction(async (tx) => {
    const s = await tx.get(ref);
    if (!s.exists) throw new HttpsError("not-found", "Trip not found.");
    const x = s.data();
    if (normName(x.driverName) !== normName(link.name)) {
      throw new HttpsError("permission-denied", "This trip is assigned to another driver.");
    }
    const cur = stageOf(x);
    if (cur !== DRIVER_STEP[stage]) {
      throw new HttpsError("failed-precondition", `This trip is at "${STAGE_LABEL[cur] || cur}". Pull down to refresh.`);
    }
    const upd = {tripPhase: stage, isInTransit: true, [`phaseTimes.${stage}`]: now, lastStageBy: "driver"};
    if (photoNeeded) {
      const pid = `${tripId}_${stage}`;
      tx.set(db.collection("users").doc(ownerUid).collection("tripPhotos").doc(pid), {tripId, stage, b64: photo,
        by: "driver", driverName: link.name, at: admin.firestore.FieldValue.serverTimestamp()});
      upd[stage === "loading_docs_uploaded" ? "loadingDocPath" : "unloadingLrPath"] = `cloud:tripPhotos/${pid}`;
    }
    tx.update(ref, upd);
    return x;
  });
  await notifyUser(ownerUid, `${trip.vehicleNo || "Trip"}: ${STAGE_LABEL[stage]}`,
      `${link.name} marked the trip ${STAGE_LABEL[stage]}${trip.route ? ` (${trip.route})` : ""}.`, "trip_stage")
      .catch((e) => logger.warn("trip stage notice", {e: String(e)}));
  return {ok: true, phase: stage, phaseName: STAGE_LABEL[stage]};
});

// ══════════════════════════════════════════════════════════════════
// NavGati Operations: tracking, alerts, staff logins, partner feeds
// (see tracking.js)
// ══════════════════════════════════════════════════════════════════
Object.assign(exports, require("./tracking"));
