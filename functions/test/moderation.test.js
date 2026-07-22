// Backend moderation/parsing tests. Run against compiled output:
//   npm test   (builds then runs `node --test test/`)
const test = require("node:test");
const assert = require("node:assert");
const {
  redactPII,
  containsContactInfo,
  deterministicChecks,
  maxRisk,
  hashDraft,
  normalizeDraft,
  checkReview,
  moderationTransition,
  isAdminAuth,
  REVIEW_TTL_MS,
  evaluateRateLimit,
  RATE_COOLDOWN_MS,
  RATE_DAILY_LIMIT,
  buildVariants,
} = require("../lib/moderation.js");
const {parseAndValidate, classifyGeminiError} = require("../lib/gemini.js");

// Builds an SDK-like ApiError: message is JSON.stringify({error:{...}}).
function apiError(httpStatus, apiStatus, extra = {}) {
  const error = {code: httpStatus, status: apiStatus, message: extra.text};
  if (extra.reason) error.details = [{reason: extra.reason}];
  return {name: "ApiError", status: httpStatus, message: JSON.stringify({error})};
}

test("redacts emails and phone numbers", () => {
  const out = redactPII("call 415-555-1234 or a@b.com near the dark lamp");
  assert.ok(!out.includes("415-555-1234"));
  assert.ok(!out.includes("a@b.com"));
  assert.match(out, /\[redacted-phone\]/);
  assert.match(out, /\[redacted-email\]/);
  assert.ok(containsContactInfo("reach me at a@b.com"));
  assert.ok(!containsContactInfo("just a normal sentence"));
});

test("deterministic: allows a clean condition report", () => {
  const r = deterministicChecks(
    "Poor lighting at bus stop",
    "The sidewalk near the bus stop is very dark at night."
  );
  assert.equal(r.hardBlock, false);
  assert.equal(r.peopleTargeting, false);
  assert.equal(r.risk, "low");
});

test("deterministic: blocks people-targeting content", () => {
  const r = deterministicChecks(
    "Creepy man here",
    "That homeless guy is dangerous and following people."
  );
  assert.equal(r.peopleTargeting, true);
  assert.equal(r.hardBlock, true);
  assert.equal(r.risk, "high");
});

test("deterministic: flags private identification", () => {
  const r = deterministicChecks(
    "Report",
    "The plate number is 7ABC123 and phone 415-555-1234"
  );
  assert.equal(r.privateIdentification, true);
  assert.equal(r.hardBlock, true);
});

test("deterministic: flags spam/nonsense", () => {
  const r = deterministicChecks("aaaaaaa", "go to http://spam.example now");
  assert.equal(r.spam, true);
});

test("parseAndValidate: valid JSON", () => {
  const v = parseAndValidate(
    JSON.stringify({
      riskLevel: "medium",
      suggestedTitle: "x",
      suggestedDescription: "y",
      suggestedCategory: "poorLighting",
      suggestedSeverity: "high",
      detectedPeopleTargeting: false,
      detectedPrivateIdentificationRisk: false,
      detectedAbusiveOrInappropriateContent: false,
      detectedSpamOrNonsense: false,
      moderationReasons: ["r1"],
      suggestedTags: ["t1"],
    })
  );
  assert.equal(v.riskLevel, "medium");
  assert.equal(v.suggestedCategory, "poorLighting");
  assert.deepEqual(v.suggestedTags, ["t1"]);
});

test("parseAndValidate: malformed JSON throws typed error", () => {
  try {
    parseAndValidate("not json");
    assert.fail("should have thrown");
  } catch (e) {
    assert.equal(e.code, "internal");
  }
});

test("parseAndValidate: bad enums fall back to safe defaults", () => {
  const v = parseAndValidate(
    JSON.stringify({
      riskLevel: "nope",
      suggestedCategory: "bad",
      suggestedSeverity: "bad",
    })
  );
  assert.equal(v.riskLevel, "low");
  assert.equal(v.suggestedCategory, "other");
  assert.equal(v.suggestedSeverity, "low");
});

test("maxRisk picks the higher risk", () => {
  assert.equal(maxRisk("low", "high"), "high");
  assert.equal(maxRisk("medium", "low"), "medium");
  assert.equal(maxRisk("low", "low"), "low");
});

test("PII blocks submission (not silently modified)", () => {
  const withEmail = deterministicChecks("Dark area", "email me at a@b.com");
  assert.equal(withEmail.privateIdentification, true);
  assert.equal(withEmail.hardBlock, true);
  const withPhone = deterministicChecks("Dark area", "call 415-555-1234");
  assert.equal(withPhone.hardBlock, true);
});

// --- review binding (draft hash) --------------------------------------------

const draft = {
  title: "Poor lighting at bus stop",
  description: "Very dark at night.",
  category: "poorLighting",
  severity: "medium",
  timeOfDay: "night",
};

test("hashDraft is stable and whitespace/case-insensitive", () => {
  const messy = {
    ...draft,
    title: "  POOR   lighting at BUS stop ",
    description: "very  dark at NIGHT. ",
  };
  assert.equal(hashDraft(draft), hashDraft(messy));
  assert.equal(normalizeDraft(draft), normalizeDraft(messy));
});

test("changed content produces a different hash (requires re-review)", () => {
  const changed = {...draft, description: "Now there is a person here."};
  assert.notEqual(hashDraft(draft), hashDraft(changed));
});

test("checkReview: matching, unused, unexpired record is ok", () => {
  const now = 1000;
  const rec = {
    uid: "u1",
    draftHash: hashDraft(draft),
    used: false,
    expiresAt: now + REVIEW_TTL_MS,
  };
  assert.equal(checkReview(rec, {uid: "u1", hash: hashDraft(draft), nowMs: now}),
    "ok");
});

test("checkReview rejects missing / wrong user / used / expired / mismatch", () => {
  const h = hashDraft(draft);
  const base = {uid: "u1", draftHash: h, used: false, expiresAt: 5000};
  assert.equal(checkReview(null, {uid: "u1", hash: h, nowMs: 1000}), "missing");
  assert.equal(
    checkReview({...base, uid: "other"}, {uid: "u1", hash: h, nowMs: 1000}),
    "wrong_user");
  assert.equal(
    checkReview({...base, used: true}, {uid: "u1", hash: h, nowMs: 1000}),
    "used");
  assert.equal(
    checkReview(base, {uid: "u1", hash: h, nowMs: 9999}),
    "expired");
  assert.equal(
    checkReview(base, {uid: "u1", hash: "different", nowMs: 1000}),
    "mismatch");
});

// --- admin + transitions ----------------------------------------------------

test("isAdminAuth only true for admin==true claim", () => {
  assert.equal(isAdminAuth({admin: true}), true);
  assert.equal(isAdminAuth({admin: false}), false);
  assert.equal(isAdminAuth({admin: "true"}), false);
  assert.equal(isAdminAuth({}), false);
  assert.equal(isAdminAuth(undefined), false);
});

test("moderationTransition validates state changes", () => {
  assert.deepEqual(moderationTransition("mark_reviewed", "active"),
    {ok: true, moderationStatus: "reviewed"});
  assert.deepEqual(moderationTransition("hide", "active"),
    {ok: true, reportStatus: "hidden"});
  assert.equal(moderationTransition("hide", "hidden").ok, false);
  assert.deepEqual(moderationTransition("restore", "hidden"),
    {ok: true, reportStatus: "active"});
  assert.equal(moderationTransition("restore", "active").ok, false);
});

// --- Gemini error classification (regression: "generate" contains "rate") ---

test("plain error mentioning generateContent is NOT quota", () => {
  const err = new Error(
    "call to models/gemini-2.5-flash-lite:generateContent failed"
  );
  assert.equal(classifyGeminiError(err).category, "network");
});

test("404 model error mentioning generateContent is model_unavailable", () => {
  const err = apiError(404, "NOT_FOUND", {
    text: "models/gemini-2.5-flash-lite is not supported for generateContent.",
  });
  assert.equal(classifyGeminiError(err).category, "model_unavailable");
});

test("free-text RESOURCE_EXHAUSTED (not structured) is NOT quota", () => {
  const err = new Error("something RESOURCE_EXHAUSTED-like in generateContent");
  assert.notEqual(classifyGeminiError(err).category, "quota");
});

test("genuine 429 is quota", () => {
  assert.equal(classifyGeminiError(apiError(429, "RESOURCE_EXHAUSTED")).category,
    "quota");
});

test("structured RESOURCE_EXHAUSTED status is quota", () => {
  const err = {name: "ApiError", status: 200,
    message: JSON.stringify({error: {status: "RESOURCE_EXHAUSTED"}})};
  assert.equal(classifyGeminiError(err).category, "quota");
});

test("invalid API key -> invalid_key", () => {
  const err = apiError(400, "INVALID_ARGUMENT", {reason: "API_KEY_INVALID"});
  assert.equal(classifyGeminiError(err).category, "invalid_key");
});

test("disabled Generative Language API -> api_disabled", () => {
  const err = apiError(403, "PERMISSION_DENIED", {reason: "SERVICE_DISABLED"});
  assert.equal(classifyGeminiError(err).category, "api_disabled");
});

test("403 without reason -> permission_denied", () => {
  assert.equal(classifyGeminiError(apiError(403, "PERMISSION_DENIED")).category,
    "permission_denied");
});

test("400 invalid request -> invalid_request", () => {
  assert.equal(classifyGeminiError(apiError(400, "INVALID_ARGUMENT")).category,
    "invalid_request");
});

test("AbortError -> timeout", () => {
  const err = new Error("aborted");
  err.name = "AbortError";
  assert.equal(classifyGeminiError(err).category, "timeout");
});

test("500 -> server", () => {
  assert.equal(classifyGeminiError(apiError(500, "INTERNAL")).category, "server");
});

// --- app-level rate limiting (distinct from provider quota) ------------------

const rateOpts = (nowMs, dayKey) => ({
  nowMs, dayKey, cooldownMs: RATE_COOLDOWN_MS, dailyLimit: RATE_DAILY_LIMIT,
});

test("rate limit: first request is allowed", () => {
  const d = evaluateRateLimit({}, rateOpts(1_000_000, "2026-07-21"));
  assert.equal(d.allowed, true);
  assert.equal(d.dailyCount, 0);
});

test("rate limit: second request inside cooldown is AI_RATE_LIMITED", () => {
  const now = 1_000_000;
  const state = {lastAt: now - 2000, dayKey: "2026-07-21", count: 1};
  const d = evaluateRateLimit(state, rateOpts(now, "2026-07-21"));
  assert.equal(d.allowed, false);
  assert.equal(d.reason, "AI_RATE_LIMITED");
  assert.ok(d.cooldownRemainingSeconds > 0);
});

test("rate limit: request after cooldown is allowed", () => {
  const now = 1_000_000;
  const state = {lastAt: now - (RATE_COOLDOWN_MS + 1000), dayKey: "2026-07-21", count: 3};
  const d = evaluateRateLimit(state, rateOpts(now, "2026-07-21"));
  assert.equal(d.allowed, true);
  assert.equal(d.dailyCount, 3);
});

test("rate limit: at daily limit (same day) is AI_DAILY_LIMIT", () => {
  const now = 1_000_000;
  const state = {lastAt: now - 60_000, dayKey: "2026-07-21", count: RATE_DAILY_LIMIT};
  const d = evaluateRateLimit(state, rateOpts(now, "2026-07-21"));
  assert.equal(d.allowed, false);
  assert.equal(d.reason, "AI_DAILY_LIMIT");
});

test("rate limit: daily count resets on a new day", () => {
  const now = 1_000_000;
  // Yesterday's doc was at the cap; today it resets to 0 -> allowed.
  const state = {lastAt: now - 60_000, dayKey: "2026-07-20", count: RATE_DAILY_LIMIT};
  const d = evaluateRateLimit(state, rateOpts(now, "2026-07-21"));
  assert.equal(d.allowed, true);
  assert.equal(d.dailyCount, 0);
});

// --- review variants (apply suggestions keeps a valid, trusted review) -------

const variantInput = {
  title: "Creepy man at stop",
  description: "That homeless guy is dangerous and follows people.",
  category: "unsafeWaitingArea",
  severity: "high",
  timeOfDay: "night",
  suggestedTitle: "Feels unsafe at bus stop at night",
  suggestedDescription: "The waiting area near the stop feels unsafe after dark.",
  suggestedCategory: "isolatedBusStop",
  suggestedSeverity: "medium",
  suggestedTags: ["lighting"],
  aiRiskLevel: "high",
  aiReasons: ["Appears to describe or target a person."],
  aiDetectedPeopleTargeting: true,
  aiDetectedPrivateIdentificationRisk: false,
  aiDetectedAbusiveOrInappropriateContent: false,
  aiDetectedSpamOrNonsense: false,
};

test("buildVariants: four variants with distinct hashes", () => {
  const v = buildVariants(variantInput);
  const hashes = [v.original.hash, v.wording.hash, v.catsev.hash, v.all.hash];
  assert.equal(new Set(hashes).size, 4);
});

test("buildVariants: blocked original, clean AI wording is submittable", () => {
  const v = buildVariants(variantInput);
  assert.equal(v.original.decision.shouldBlock, true); // targeting original
  assert.equal(v.wording.decision.shouldBlock, false); // AI clean rewrite
  assert.equal(v.all.decision.shouldBlock, false); // clean wording + cat/sev
  assert.equal(v.catsev.decision.shouldBlock, true); // keeps original wording
});

test("buildVariants: catsev changes only category/severity", () => {
  const v = buildVariants(variantInput);
  assert.equal(v.catsev.content.title, variantInput.title);
  assert.equal(v.catsev.content.description, variantInput.description);
  assert.equal(v.catsev.content.category, variantInput.suggestedCategory);
  assert.equal(v.catsev.content.severity, variantInput.suggestedSeverity);
});

function reviewRecordFrom(v, overrides = {}) {
  const variantsByHash = {};
  for (const k of ["original", "wording", "catsev", "all"]) {
    variantsByHash[v[k].hash] = v[k].decision;
  }
  return {
    uid: "u1",
    hashes: Object.keys(variantsByHash),
    variantsByHash,
    used: false,
    expiresAt: 1_000_000 + REVIEW_TTL_MS,
    ...overrides,
  };
}

test("submit: each applied variant hash verifies as ok", () => {
  const v = buildVariants(variantInput);
  const rec = reviewRecordFrom(v);
  for (const k of ["original", "wording", "catsev", "all"]) {
    assert.equal(
      checkReview(rec, {uid: "u1", hash: v[k].hash, nowMs: 1_000_000}),
      "ok"
    );
  }
});

test("submit: forged/unknown variant hash is rejected (mismatch)", () => {
  const v = buildVariants(variantInput);
  const rec = reviewRecordFrom(v);
  assert.equal(
    checkReview(rec, {uid: "u1", hash: "deadbeef", nowMs: 1_000_000}),
    "mismatch"
  );
});

test("submit: manual edit (not a variant) requires re-review", () => {
  const v = buildVariants(variantInput);
  const rec = reviewRecordFrom(v);
  const edited = hashDraft({
    title: "Something the user typed manually",
    description: "totally different",
    category: "poorLighting",
    severity: "low",
    timeOfDay: "night",
  });
  assert.equal(
    checkReview(rec, {uid: "u1", hash: edited, nowMs: 1_000_000}),
    "mismatch"
  );
});

test("submit: used review evidence cannot be reused", () => {
  const v = buildVariants(variantInput);
  const rec = reviewRecordFrom(v, {used: true});
  assert.equal(
    checkReview(rec, {uid: "u1", hash: v.all.hash, nowMs: 1_000_000}),
    "used"
  );
});

test("submit: expired review evidence is rejected", () => {
  const v = buildVariants(variantInput);
  const rec = reviewRecordFrom(v, {expiresAt: 500});
  assert.equal(
    checkReview(rec, {uid: "u1", hash: v.all.hash, nowMs: 1_000_000}),
    "expired"
  );
});
