import {onCall, HttpsError} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";
import * as admin from "firebase-admin";
import {
  CATEGORY_IDS,
  SEVERITY_IDS,
  TIME_IDS,
  LIMITS,
  REVIEW_TTL_MS,
  RATE_COOLDOWN_MS,
  RATE_DAILY_LIMIT,
  asString,
  oneOf,
  redactPII,
  deterministicChecks,
  maxRisk,
  dedupe,
  hashDraft,
  checkReview,
  isAdminAuth,
  moderationTransition,
  ModerationAction,
  evaluateRateLimit,
  utcDayKey,
  buildVariants,
  VariantKey,
  VariantDecision,
} from "./moderation";
import {reviewWithGemini} from "./gemini";
import * as logger from "firebase-functions/logger";

if (admin.apps.length === 0) {
  admin.initializeApp();
}

// Backend Google Maps server key lives ONLY in a Cloud Functions secret —
// never in the app. This one key currently allows Places API (New) + Routes API.
// TODO(secret-rename): consider renaming this secret to GOOGLE_MAPS_SERVER_API_KEY
// later since it is no longer Places-only. Not migrating now to avoid churn.
const googlePlacesApiKey = defineSecret("GOOGLE_PLACES_API_KEY");

// Gemini Developer API key — backend-only secret. Never shipped to the app.
const geminiApiKey = defineSecret("GEMINI_API_KEY");

const PLACES_ENDPOINT =
  "https://places.googleapis.com/v1/places:searchText";
const ROUTES_ENDPOINT =
  "https://routes.googleapis.com/directions/v2:computeRoutes";
const MAX_QUERY_LENGTH = 120;
const MAX_RESULTS = 8;
// ~10 miles, used to bias (not restrict) place search toward the user.
const BIAS_RADIUS_METERS = 16093.4;

/** True if lat/lng are present, numeric and within valid ranges. */
function isValidCoord(lat: unknown, lng: unknown): lat is number {
  return (
    typeof lat === "number" &&
    typeof lng === "number" &&
    !Number.isNaN(lat) &&
    !Number.isNaN(lng) &&
    lat >= -90 &&
    lat <= 90 &&
    lng >= -180 &&
    lng <= 180
  );
}

/** Validates a latitude/longitude pair, throwing HttpsError if invalid. */
function requireCoord(lat: unknown, lng: unknown, label: string): {
  latitude: number;
  longitude: number;
} {
  if (
    typeof lat !== "number" ||
    typeof lng !== "number" ||
    Number.isNaN(lat) ||
    Number.isNaN(lng) ||
    lat < -90 ||
    lat > 90 ||
    lng < -180 ||
    lng > 180
  ) {
    throw new HttpsError(
      "invalid-argument",
      `Invalid ${label} coordinates.`
    );
  }
  return {latitude: lat, longitude: lng};
}

interface PlaceResult {
  name: string;
  address: string;
  latitude: number;
  longitude: number;
}

/**
 * Callable: text search for a place / bus stop / address.
 * Input:  { query: string }
 * Output: { results: PlaceResult[] }  (max 8, sanitized — no raw Google data)
 */
export const searchPlacesText = onCall(
  {secrets: [googlePlacesApiKey], region: "us-central1"},
  async (request): Promise<{results: PlaceResult[]}> => {
    const query = String(request.data?.query ?? "").trim();

    if (query.length === 0) {
      throw new HttpsError("invalid-argument", "A search query is required.");
    }
    if (query.length > MAX_QUERY_LENGTH) {
      throw new HttpsError(
        "invalid-argument",
        "Search query is too long."
      );
    }

    // Optional location bias: prefer places near the user (falls back to a
    // plain search when no valid coordinates are provided).
    const lat = request.data?.latitude;
    const lng = request.data?.longitude;
    const requestBody: Record<string, unknown> = {
      textQuery: query,
      maxResultCount: MAX_RESULTS,
    };
    if (isValidCoord(lat, lng)) {
      requestBody.locationBias = {
        circle: {
          center: {latitude: lat, longitude: lng},
          radius: BIAS_RADIUS_METERS,
        },
      };
    }

    let response: Response;
    try {
      response = await fetch(PLACES_ENDPOINT, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Goog-Api-Key": googlePlacesApiKey.value(),
          "X-Goog-FieldMask":
            "places.displayName,places.formattedAddress,places.location",
        },
        body: JSON.stringify(requestBody),
      });
    } catch {
      // Do not surface network internals or the key.
      throw new HttpsError("unavailable", "Place search is unavailable.");
    }

    if (!response.ok) {
      throw new HttpsError(
        "internal",
        `Place search failed (status ${response.status}).`
      );
    }

    const body = (await response.json()) as {places?: unknown[]};
    const places = Array.isArray(body.places) ? body.places : [];

    const results: PlaceResult[] = [];
    for (const raw of places) {
      const p = raw as {
        displayName?: {text?: string};
        formattedAddress?: string;
        location?: {latitude?: number; longitude?: number};
      };
      const lat = p.location?.latitude;
      const lng = p.location?.longitude;
      if (typeof lat !== "number" || typeof lng !== "number") continue;
      results.push({
        name: p.displayName?.text ?? "",
        address: p.formattedAddress ?? "",
        latitude: lat,
        longitude: lng,
      });
      if (results.length >= MAX_RESULTS) break;
    }

    return {results};
  }
);

interface WalkingRouteResult {
  encodedPolyline: string;
  distanceMeters: number;
  durationSeconds: number;
}

/**
 * Callable: compute a WALKING route between two points via Routes API.
 * Input:  { originLatitude, originLongitude,
 *           destinationLatitude, destinationLongitude }
 * Output: { encodedPolyline, distanceMeters, durationSeconds } (sanitized).
 */
export const computeWalkingRoute = onCall(
  {secrets: [googlePlacesApiKey], region: "us-central1"},
  async (request): Promise<WalkingRouteResult> => {
    const d = request.data ?? {};
    const origin = requireCoord(d.originLatitude, d.originLongitude, "origin");
    const destination = requireCoord(
      d.destinationLatitude,
      d.destinationLongitude,
      "destination"
    );

    let response: Response;
    try {
      response = await fetch(ROUTES_ENDPOINT, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Goog-Api-Key": googlePlacesApiKey.value(),
          "X-Goog-FieldMask":
            "routes.duration,routes.distanceMeters," +
            "routes.polyline.encodedPolyline",
        },
        body: JSON.stringify({
          origin: {location: {latLng: origin}},
          destination: {location: {latLng: destination}},
          travelMode: "WALK",
          polylineEncoding: "ENCODED_POLYLINE",
        }),
      });
    } catch {
      throw new HttpsError("unavailable", "Route service is unavailable.");
    }

    if (!response.ok) {
      throw new HttpsError(
        "internal",
        `Route request failed (status ${response.status}).`
      );
    }

    const body = (await response.json()) as {
      routes?: Array<{
        distanceMeters?: number;
        duration?: string;
        polyline?: {encodedPolyline?: string};
      }>;
    };

    const route = Array.isArray(body.routes) ? body.routes[0] : undefined;
    const encodedPolyline = route?.polyline?.encodedPolyline;
    if (!route || typeof encodedPolyline !== "string") {
      throw new HttpsError("not-found", "No walking route found.");
    }

    // Routes API returns duration like "845s".
    const durationSeconds = parseInt(
      String(route.duration ?? "0").replace("s", ""),
      10
    );

    return {
      encodedPolyline,
      distanceMeters:
        typeof route.distanceMeters === "number" ? route.distanceMeters : 0,
      durationSeconds: Number.isNaN(durationSeconds) ? 0 : durationSeconds,
    };
  }
);

// ---------------------------------------------------------------------------
// AI report review + secure submission
// ---------------------------------------------------------------------------

/**
 * App-level throttle (distinct from Gemini quota). Reserves an attempt: records
 * the cooldown timestamp and normalizes today's count, but does NOT increment
 * the daily count — so a failed Gemini call does not consume the daily
 * allowance. Throws a typed `resource-exhausted` error with `details.reason`
 * (AI_RATE_LIMITED for cooldown, AI_DAILY_LIMIT for the daily cap).
 */
async function reserveReview(uid: string): Promise<void> {
  const ref = admin.firestore().doc(`aiUsage/${uid}`);
  await admin.firestore().runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data() ?? {};
    const nowMs = Date.now();
    const dayKey = utcDayKey(nowMs);
    const decision = evaluateRateLimit(data, {
      nowMs,
      dayKey,
      cooldownMs: RATE_COOLDOWN_MS,
      dailyLimit: RATE_DAILY_LIMIT,
    });

    if (!decision.allowed) {
      // Safe log: reason + counts only. No UID, text, key, prompt, or PII.
      logger.warn("rate_limit_blocked", {
        reason: decision.reason,
        cooldownRemainingSeconds: decision.cooldownRemainingSeconds,
        dailyCount: decision.dailyCount,
        dailyLimit: decision.dailyLimit,
      });
      const message =
        decision.reason === "AI_DAILY_LIMIT" ?
          "Daily AI review limit reached. Please try again tomorrow." :
          "Please wait a few seconds before reviewing again.";
      throw new HttpsError("resource-exhausted", message, {
        reason: decision.reason,
        cooldownRemainingSeconds: decision.cooldownRemainingSeconds,
      });
    }

    // Reserve the attempt: update cooldown timestamp + normalize today's count
    // (reset on a new day). Deliberately NO increment here.
    tx.set(
      ref,
      {lastAt: nowMs, dayKey, count: decision.dailyCount},
      {merge: true}
    );
    logger.info("rate_limit_allowed", {
      reason: null,
      cooldownRemainingSeconds: 0,
      dailyCount: decision.dailyCount,
      dailyLimit: decision.dailyLimit,
    });
  });
}

/** Increments the daily count AFTER a successful Gemini review only. */
async function recordReviewSuccess(uid: string): Promise<void> {
  const ref = admin.firestore().doc(`aiUsage/${uid}`);
  await admin.firestore().runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data() ?? {};
    const dayKey = utcDayKey(Date.now());
    const todayCount =
      data.dayKey === dayKey && typeof data.count === "number" ?
        data.count :
        0;
    tx.set(ref, {dayKey, count: todayCount + 1}, {merge: true});
  });
}

/**
 * Callable: review a report DRAFT with deterministic checks + Gemini.
 * Only REDACTED title/description are sent to Gemini. A single-use review
 * record (hash of the exact draft) is written so submitReport can verify the
 * submission matches what was reviewed. Returns the review + reviewId.
 */
export const analyzeReportDraft = onCall(
  {secrets: [geminiApiKey], region: "us-central1"},
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Sign in to review a report.");
    }
    const d = request.data ?? {};
    // ORIGINAL (un-redacted) content — this is what the user will submit.
    const title = asString(d.title, LIMITS.title).trim();
    const description = asString(d.description, LIMITS.description).trim();
    if (title.length === 0) {
      throw new HttpsError("invalid-argument", "A title is required to review.");
    }
    const category = oneOf(d.selectedCategory, CATEGORY_IDS, "other");
    const severity = oneOf(d.selectedSeverity, SEVERITY_IDS, "low");
    const timeOfDay = oneOf(d.timeOfDay, TIME_IDS, "night");

    // App-level throttle BEFORE the provider call (no daily increment yet).
    await reserveReview(uid);

    // Only REDACTED text is ever sent to Gemini.
    const ai = await reviewWithGemini(geminiApiKey.value(), {
      title: redactPII(title),
      description: redactPII(description),
      category,
      severity,
      timeOfDay,
    });

    // Count only SUCCESSFUL reviews toward the daily allowance.
    await recordReviewSuccess(uid);

    // Build the four trusted variants (original / wording / catsev / all),
    // each with its own content hash + safety decision. Deterministic checks
    // are combined per variant; the LLM alone never decides a hard block.
    const variants = buildVariants({
      title,
      description,
      category,
      severity,
      timeOfDay,
      suggestedTitle: ai.suggestedTitle || title,
      suggestedDescription: ai.suggestedDescription || description,
      suggestedCategory: ai.suggestedCategory,
      suggestedSeverity: ai.suggestedSeverity,
      suggestedTags: ai.suggestedTags,
      aiRiskLevel: ai.riskLevel,
      aiReasons: ai.moderationReasons,
      aiDetectedPeopleTargeting: ai.detectedPeopleTargeting,
      aiDetectedPrivateIdentificationRisk:
        ai.detectedPrivateIdentificationRisk,
      aiDetectedAbusiveOrInappropriateContent:
        ai.detectedAbusiveOrInappropriateContent,
      aiDetectedSpamOrNonsense: ai.detectedSpamOrNonsense,
    });

    // Persist the set of allowed hashes + per-variant decisions (single-use).
    const nowMs = Date.now();
    const reviewRef = admin.firestore().collection("reviewDrafts").doc();
    const variantsByHash: Record<string, VariantDecision> = {};
    (Object.keys(variants) as VariantKey[]).forEach((k) => {
      variantsByHash[variants[k].hash] = variants[k].decision;
    });
    await reviewRef.set({
      uid,
      hashes: Object.keys(variantsByHash),
      variantsByHash,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      expiresAt: nowMs + REVIEW_TTL_MS, // epoch ms, checked at submit
      expireAt: admin.firestore.Timestamp.fromMillis(nowMs + REVIEW_TTL_MS),
      used: false,
    });

    const o = variants.original.decision;
    return {
      reviewId: reviewRef.id,
      riskLevel: o.riskLevel,
      shouldBlockSubmission: o.shouldBlock,
      moderationReasons: o.moderationReasons,
      suggestedTitle: ai.suggestedTitle || title,
      suggestedDescription: ai.suggestedDescription || description,
      suggestedCategory: ai.suggestedCategory,
      suggestedSeverity: ai.suggestedSeverity,
      suggestedTags: ai.suggestedTags,
      detectedPeopleTargeting: o.detectedPeopleTargeting,
      detectedPrivateIdentificationRisk: o.detectedPrivateIdentificationRisk,
      detectedAbusiveOrInappropriateContent:
        o.detectedAbusiveOrInappropriateContent,
      detectedSpamOrNonsense: o.detectedSpamOrNonsense,
      variants: {
        original: {shouldBlock: variants.original.decision.shouldBlock},
        wording: {shouldBlock: variants.wording.decision.shouldBlock},
        catsev: {shouldBlock: variants.catsev.decision.shouldBlock},
        all: {shouldBlock: variants.all.decision.shouldBlock},
      },
    };
  }
);

/** Maps a review-check failure to a user-facing message. */
function reviewFailureMessage(check: string): string {
  switch (check) {
    case "expired":
      return "Your review expired. Please review this report again.";
    case "used":
      return "That review was already used. Please review again.";
    case "mismatch":
      return "The report changed since it was reviewed. Please re-review.";
    default:
      return "Please review this report before submitting.";
  }
}

/**
 * Callable: securely create a report. Requires a valid, single-use review that
 * matches the EXACT submitted content. Public report doc carries NO moderation
 * detail; AI/moderator metadata + audit go to admin-only `reportModeration`.
 * The original user text is stored verbatim (PII is blocked, never redacted).
 */
export const submitReport = onCall(
  {region: "us-central1"},
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Sign in to submit a report.");
    }
    const d = request.data ?? {};

    const reviewId = asString(d.reviewId, 128).trim();
    if (reviewId.length === 0) {
      throw new HttpsError(
        "failed-precondition",
        "Please review this report before submitting."
      );
    }

    // Store the ORIGINAL user text verbatim (no redaction of the report).
    const title = asString(d.title, LIMITS.title).trim();
    if (title.length === 0) {
      throw new HttpsError("invalid-argument", "A title is required.");
    }
    const description = asString(d.description, LIMITS.description).trim();
    const category = oneOf(d.category, CATEGORY_IDS, "other");
    const severity = oneOf(d.severity, SEVERITY_IDS, "low");
    const timeOfDay = oneOf(d.timeOfDay, TIME_IDS, "night");
    const {latitude, longitude} = requireCoord(
      d.latitude,
      d.longitude,
      "report"
    );
    const geohash = asString(d.geohash, 12)
      .toLowerCase()
      .replace(/[^0-9bcdefghjkmnpqrstuvwxyz]/g, "");
    if (geohash.length === 0) {
      throw new HttpsError("invalid-argument", "Missing location geohash.");
    }
    const anonymous = d.anonymous === true;
    const placeLabelRaw = asString(d.placeLabel, 200).trim();
    const placeLabel = placeLabelRaw.length ? placeLabelRaw : null;

    // Authoritative deterministic checks on the ORIGINAL text (detects PII).
    const det = deterministicChecks(title, description);
    const hash = hashDraft({title, description, category, severity, timeOfDay});

    const db = admin.firestore();
    const reviewRef = db.collection("reviewDrafts").doc(reviewId);
    const reportRef = db.collection("reports").doc();
    const modRef = db.collection("reportModeration").doc(reportRef.id);

    const result = await db.runTransaction(async (tx) => {
      const reviewSnap = await tx.get(reviewRef);
      const record = reviewSnap.exists ? reviewSnap.data() : null;
      const check = checkReview(record, {uid, hash, nowMs: Date.now()});
      if (check !== "ok") {
        throw new HttpsError("failed-precondition", reviewFailureMessage(check));
      }

      // Trusted decision for THIS EXACT content comes from the matching
      // variant (keyed by hash), combined with authoritative deterministic
      // checks on the submitted text.
      const variantsByHash =
        (record?.variantsByHash ?? {}) as Record<
          string,
          Record<string, unknown>
        >;
      const decision = (variantsByHash[hash] ?? {}) as Record<string, unknown>;
      const aiBlock = decision.shouldBlock === true;
      if (det.hardBlock || aiBlock) {
        const reasons = dedupe(
          [
            ...det.reasons,
            ...((decision.moderationReasons as string[]) ?? []),
          ],
          LIMITS.maxReasons
        );
        throw new HttpsError(
          "failed-precondition",
          "This report needs editing before it can be posted. Remove any " +
            "names or contact details and re-review.",
          {moderationReasons: reasons}
        );
      }

      const variantRisk = oneOf(
        decision.riskLevel,
        ["low", "medium", "high"] as const,
        "low"
      );
      const finalRisk = maxRisk(det.risk, variantRisk);
      const reasons = dedupe(
        [...det.reasons, ...((decision.moderationReasons as string[]) ?? [])],
        LIMITS.maxReasons
      );
      const anyDetected =
        det.peopleTargeting ||
        det.privateIdentification ||
        det.abusive ||
        det.spam ||
        decision.detectedPeopleTargeting === true ||
        decision.detectedPrivateIdentificationRisk === true ||
        decision.detectedAbusiveOrInappropriateContent === true ||
        decision.detectedSpamOrNonsense === true;
      const moderationStatus =
        finalRisk !== "low" || det.unsupportedAccusation || anyDetected ?
          "flagged" :
          "pending";

      const now = admin.firestore.FieldValue.serverTimestamp();
      const geopoint = new admin.firestore.GeoPoint(latitude, longitude);

      // PUBLIC report — no moderation detail.
      tx.set(reportRef, {
        uid,
        title,
        description,
        category,
        severity,
        timeOfDay,
        latitude,
        longitude,
        geohash,
        position: {geohash, geopoint},
        placeLabel,
        photoUrl: null,
        status: "active",
        confirmationsCount: 0,
        resolvedCount: 0,
        helpfulCount: 0,
        anonymous,
        createdAt: now,
        updatedAt: now,
      });

      // ADMIN-ONLY moderation record.
      tx.set(modRef, {
        reportId: reportRef.id,
        uid,
        title,
        description,
        category,
        severity,
        placeLabel,
        status: "active",
        aiReviewed: true,
        aiRiskLevel: finalRisk,
        aiModerationReasons: reasons,
        aiSuggestedTags: (decision.suggestedTags as string[]) ?? [],
        aiDetectedPeopleTargeting: decision.detectedPeopleTargeting === true,
        aiDetectedPrivateIdentificationRisk:
          decision.detectedPrivateIdentificationRisk === true,
        aiDetectedAbusiveOrInappropriateContent:
          decision.detectedAbusiveOrInappropriateContent === true,
        aiDetectedSpamOrNonsense: decision.detectedSpamOrNonsense === true,
        moderationStatus,
        moderationCreatedAt: now,
        reviewedBy: null,
        reviewedAt: null,
        createdAt: now,
        updatedAt: now,
      });

      tx.set(modRef.collection("events").doc(), {
        action: "submitted",
        by: uid,
        at: now,
      });

      // Consume the review (single-use).
      tx.update(reviewRef, {used: true, usedAt: now});

      return {reportId: reportRef.id, moderationStatus};
    });

    return result;
  }
);

// ---------------------------------------------------------------------------
// Admin moderation (custom-claim protected callables)
// ---------------------------------------------------------------------------

function requireAdmin(request: {auth?: {uid?: string; token?: unknown}}): string {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  if (!isAdminAuth(request.auth?.token as {admin?: unknown} | undefined)) {
    throw new HttpsError("permission-denied", "Admin access required.");
  }
  return uid;
}

/**
 * Admin callable: mark reviewed / hide / restore a report. Verifies the admin
 * claim, validates the transition, writes reviewedBy/reviewedAt/updatedAt, and
 * appends an audit event. Never overwrites unrelated report fields.
 */
export const moderateReport = onCall(
  {region: "us-central1"},
  async (request) => {
    const adminUid = requireAdmin(request);
    const d = request.data ?? {};
    const reportId = asString(d.reportId, 128).trim();
    const action = oneOf(
      d.action,
      ["mark_reviewed", "hide", "restore"] as const,
      "mark_reviewed"
    ) as ModerationAction;
    if (reportId.length === 0) {
      throw new HttpsError("invalid-argument", "reportId is required.");
    }

    const db = admin.firestore();
    const reportRef = db.collection("reports").doc(reportId);
    const modRef = db.collection("reportModeration").doc(reportId);

    await db.runTransaction(async (tx) => {
      const reportSnap = await tx.get(reportRef);
      if (!reportSnap.exists) {
        throw new HttpsError("not-found", "Report not found.");
      }
      const currentStatus = (reportSnap.data()?.status ?? "active") as string;
      const t = moderationTransition(action, currentStatus);
      if (!t.ok) {
        throw new HttpsError("failed-precondition", "Invalid moderation action.");
      }

      const now = admin.firestore.FieldValue.serverTimestamp();
      const modUpdate: Record<string, unknown> = {
        reviewedBy: adminUid,
        reviewedAt: now,
        updatedAt: now,
      };
      if (t.moderationStatus) modUpdate.moderationStatus = t.moderationStatus;
      if (t.reportStatus) {
        modUpdate.status = t.reportStatus;
        tx.update(reportRef, {status: t.reportStatus, updatedAt: now});
      }
      // Upsert so legacy reports without a moderation doc still work.
      tx.set(modRef, {reportId, ...modUpdate}, {merge: true});
      tx.set(modRef.collection("events").doc(), {
        action,
        by: adminUid,
        at: now,
      });
    });

    return {ok: true};
  }
);

/**
 * Admin callable: resolve a user-submitted flag. Marks the flag reviewed
 * (or actions a hide of the flagged report), writing reviewedBy/reviewedAt and
 * an audit trail.
 */
export const resolveFlag = onCall(
  {region: "us-central1"},
  async (request) => {
    const adminUid = requireAdmin(request);
    const d = request.data ?? {};
    const flagId = asString(d.flagId, 128).trim();
    const action = oneOf(
      d.action,
      ["mark_reviewed", "hide"] as const,
      "mark_reviewed"
    );
    if (flagId.length === 0) {
      throw new HttpsError("invalid-argument", "flagId is required.");
    }

    const db = admin.firestore();
    const flagRef = db.collection("flaggedReports").doc(flagId);

    await db.runTransaction(async (tx) => {
      const flagSnap = await tx.get(flagRef);
      if (!flagSnap.exists) {
        throw new HttpsError("not-found", "Flag not found.");
      }
      const reportId = (flagSnap.data()?.reportId ?? "") as string;
      const now = admin.firestore.FieldValue.serverTimestamp();

      if (action === "hide" && reportId.length > 0) {
        const reportRef = db.collection("reports").doc(reportId);
        const modRef = db.collection("reportModeration").doc(reportId);
        const reportSnap = await tx.get(reportRef);
        if (reportSnap.exists) {
          tx.update(reportRef, {status: "hidden", updatedAt: now});
          tx.set(
            modRef,
            {
              reportId,
              status: "hidden",
              reviewedBy: adminUid,
              reviewedAt: now,
              updatedAt: now,
            },
            {merge: true}
          );
          tx.set(modRef.collection("events").doc(), {
            action: "hide_from_flag",
            by: adminUid,
            at: now,
          });
        }
        tx.update(flagRef, {
          status: "actioned",
          reviewedBy: adminUid,
          reviewedAt: now,
        });
      } else {
        tx.update(flagRef, {
          status: "reviewed",
          reviewedBy: adminUid,
          reviewedAt: now,
        });
      }
    });

    return {ok: true};
  }
);
