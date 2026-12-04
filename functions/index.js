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
  await db.collection("auditLog").add({
    action: "retention_cleanup",
    byUid: "system",
    details: done,
    at: admin.firestore.FieldValue.serverTimestamp(),
  });
  logger.info("Retention clean-up done", done);
});

// ══════════════════════════════════════════════════════════════════
// NavGati Operations: tracking, alerts, staff logins, partner feeds
// (see tracking.js)
// ══════════════════════════════════════════════════════════════════
Object.assign(exports, require("./tracking"));
