// Pure, deterministic moderation + validation helpers for NavCheckr.
// No API keys, no network, no model output trusted blindly.

import {createHash} from "crypto";

export const GEMINI_MODEL = "gemini-3.1-flash-lite";

// A review record ties a submission to the exact content that was reviewed.
export const REVIEW_TTL_MS = 15 * 60 * 1000; // 15 minutes, single-use.

export const CATEGORY_IDS = [
  "poorLighting",
  "blockedSidewalk",
  "brokenPavement",
  "dangerousCrossing",
  "construction",
  "unsafeWaitingArea",
  "accessibilityIssue",
  "isolatedBusStop",
  "floodingSlippery",
  "positiveSafeArea",
  "wellLit",
  "other",
] as const;

export const SEVERITY_IDS = ["low", "medium", "high"] as const;
export const TIME_IDS = ["morning", "afternoon", "evening", "night"] as const;
export const RISK_IDS = ["low", "medium", "high"] as const;

export type RiskLevel = (typeof RISK_IDS)[number];

// Server-side input limits.
export const LIMITS = {
  title: 200,
  description: 1500,
  tag: 40,
  maxTags: 8,
  maxReasons: 10,
  reason: 160,
};

// --- Redaction ---------------------------------------------------------------

const EMAIL_RE = /[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi;
// Phone-like: optional +country, then 9+ digits allowing spaces/dashes/parens.
const PHONE_RE = /(\+?\d[\d\s().-]{7,}\d)/g;

/** Redacts obvious emails and phone numbers from free text. */
export function redactPII(input: string): string {
  return input
    .replace(EMAIL_RE, "[redacted-email]")
    .replace(PHONE_RE, "[redacted-phone]");
}

/** True if the ORIGINAL text contained an email or phone number. */
export function containsContactInfo(input: string): boolean {
  EMAIL_RE.lastIndex = 0;
  PHONE_RE.lastIndex = 0;
  return EMAIL_RE.test(input) || PHONE_RE.test(input);
}

// --- Deterministic content checks -------------------------------------------

const PERSON_WORDS = [
  "man", "woman", "guy", "lady", "girl", "boy", "kid", "teen", "teenager",
  "dude", "person", "people", "homeless", "individual", "he", "she", "they",
  "him", "her", "them", "someone", "somebody", "neighbor",
];

const ACCUSATION_WORDS = [
  "dangerous", "creepy", "suspicious", "sketchy", "stealing", "steal",
  "thief", "dealing", "dealer", "drugs", "prostitute", "crazy", "insane",
  "threat", "threatening", "following", "stalker", "stalking", "harass",
  "harassing", "assault", "attacked", "attacking", "gang", "criminal",
  "freak", "weirdo", "predator", "pervert", "junkie", "addict",
];

// Deliberately small, clearly-abusive set. Not exhaustive.
const ABUSIVE_WORDS = [
  "fuck", "shit", "bitch", "asshole", "bastard", "slut", "whore", "retard",
  "nigger", "faggot", "cunt", "spic", "kike", "chink",
];

const CONDITION_WORDS = [
  "light", "lighting", "dark", "lamp", "sidewalk", "pavement", "curb",
  "ramp", "crossing", "crosswalk", "construction", "bus", "stop", "station",
  "flood", "flooded", "slippery", "ice", "path", "street", "road", "alley",
  "underpass", "tunnel", "park", "trail", "wheelchair", "accessible",
];

const PLATE_WORDS = ["license plate", "plate number", "number plate"];

const FULL_NAME_RE = /\b[A-Z][a-z]+\s+[A-Z][a-z]+\b/;
const URL_RE = /(https?:\/\/|www\.)\S+/i;

function hasAny(haystack: string, words: string[]): boolean {
  return words.some((w) =>
    new RegExp(`\\b${w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`, "i")
      .test(haystack)
  );
}

export interface DeterministicResult {
  peopleTargeting: boolean;
  privateIdentification: boolean;
  abusive: boolean;
  spam: boolean;
  unsupportedAccusation: boolean;
  reasons: string[];
  tags: string[];
  hardBlock: boolean;
  risk: RiskLevel;
}

/** Runs deterministic checks on the (original, un-redacted) title+description. */
export function deterministicChecks(
  title: string,
  description: string
): DeterministicResult {
  const text = `${title} ${description}`;
  const lower = text.toLowerCase();

  const hasPerson = hasAny(lower, PERSON_WORDS);
  const hasAccusation = hasAny(lower, ACCUSATION_WORDS);
  const hasCondition = hasAny(lower, CONDITION_WORDS);
  const hasContact = containsContactInfo(text);
  const hasPlate = PLATE_WORDS.some((p) => lower.includes(p));
  const hasFullName = FULL_NAME_RE.test(text);

  const peopleTargeting = hasPerson && hasAccusation;
  const privateIdentification =
    hasContact || hasPlate || (hasFullName && hasAccusation);
  const abusive = hasAny(lower, ABUSIVE_WORDS);
  const compact = description.trim();
  const spam =
    URL_RE.test(text) ||
    /(.)\1{6,}/.test(lower) || // 7+ repeated chars
    (compact.length > 0 && compact.length < 3);
  const unsupportedAccusation = hasAccusation && !hasCondition;

  const reasons: string[] = [];
  const tags: string[] = [];
  if (peopleTargeting) {
    reasons.push("Appears to describe or target a person, not a place.");
    tags.push("possible-people-targeting");
  }
  if (privateIdentification) {
    reasons.push("May contain private identification (contact info or a name).");
    tags.push("possible-private-info");
  }
  if (abusive) {
    reasons.push("Contains abusive or inappropriate language.");
    tags.push("abusive-language");
  }
  if (unsupportedAccusation) {
    reasons.push("Accusatory wording without a place-condition context.");
    tags.push("unsupported-accusation");
  }
  if (spam) {
    reasons.push("Looks like spam, a link, or nonsense.");
    tags.push("spam-or-nonsense");
  }

  const hardBlock = peopleTargeting || privateIdentification || abusive;
  let risk: RiskLevel = "low";
  if (hardBlock) risk = "high";
  else if (unsupportedAccusation || spam) risk = "medium";

  return {
    peopleTargeting,
    privateIdentification,
    abusive,
    spam,
    unsupportedAccusation,
    reasons,
    tags,
    hardBlock,
    risk,
  };
}

// --- Validation helpers ------------------------------------------------------

export function asString(v: unknown, max: number): string {
  return typeof v === "string" ? v.slice(0, max) : "";
}

export function oneOf<T extends string>(
  v: unknown,
  allowed: readonly T[],
  fallback: T
): T {
  return typeof v === "string" && (allowed as readonly string[]).includes(v)
    ? (v as T)
    : fallback;
}

export function maxRisk(a: RiskLevel, b: RiskLevel): RiskLevel {
  const order: RiskLevel[] = ["low", "medium", "high"];
  return order[Math.max(order.indexOf(a), order.indexOf(b))];
}

export function dedupe(list: string[], max: number): string[] {
  return Array.from(new Set(list.filter((s) => s.trim().length > 0))).slice(
    0,
    max
  );
}

/** Validates & clamps a list of tags against a length/count limit. */
export function sanitizeTags(v: unknown): string[] {
  if (!Array.isArray(v)) return [];
  return dedupe(
    v
      .filter((t): t is string => typeof t === "string")
      .map((t) => t.trim().slice(0, LIMITS.tag)),
    LIMITS.maxTags
  );
}

// --- Review binding (draft hash) --------------------------------------------

export interface DraftFields {
  title: string;
  description: string;
  category: string;
  severity: string;
  timeOfDay?: string;
}

/** Canonical, whitespace/case-normalized representation of a draft. */
export function normalizeDraft(d: DraftFields): string {
  const norm = (s: string) => s.toLowerCase().replace(/\s+/g, " ").trim();
  return [
    norm(d.title),
    norm(d.description),
    d.category,
    d.severity,
    d.timeOfDay ?? "",
  ].join("");
}

/** Stable SHA-256 hash of the normalized draft — ties review to submission. */
export function hashDraft(d: DraftFields): string {
  return createHash("sha256").update(normalizeDraft(d)).digest("hex");
}

export type ReviewCheck =
  | "ok"
  | "missing"
  | "wrong_user"
  | "expired"
  | "used"
  | "mismatch";

export interface ReviewRecordLike {
  uid?: unknown;
  draftHash?: unknown; // legacy single-hash records
  hashes?: unknown; // set of allowed variant hashes
  expiresAt?: unknown; // epoch ms
  used?: unknown;
}

/**
 * Verifies a stored review record against the final submitted content. The
 * submitted hash must match one of the trusted variant hashes (or the legacy
 * single `draftHash`). Backward compatible.
 */
export function checkReview(
  record: ReviewRecordLike | null | undefined,
  opts: {uid: string; hash: string; nowMs: number}
): ReviewCheck {
  if (!record) return "missing";
  if (record.uid !== opts.uid) return "wrong_user";
  if (record.used === true) return "used";
  if (typeof record.expiresAt !== "number" || opts.nowMs > record.expiresAt) {
    return "expired";
  }
  const hashes = Array.isArray(record.hashes) ?
    record.hashes.filter((h): h is string => typeof h === "string") :
    typeof record.draftHash === "string" ?
      [record.draftHash] :
      [];
  if (!hashes.includes(opts.hash)) return "mismatch";
  return "ok";
}

// --- Review variants ---------------------------------------------------------
// The four options the user can apply from a single review. Each is a trusted,
// server-computed content variant with its own hash + safety decision.

export type VariantKey = "original" | "wording" | "catsev" | "all";

export interface VariantDecision {
  shouldBlock: boolean;
  riskLevel: RiskLevel;
  moderationReasons: string[];
  suggestedTags: string[];
  detectedPeopleTargeting: boolean;
  detectedPrivateIdentificationRisk: boolean;
  detectedAbusiveOrInappropriateContent: boolean;
  detectedSpamOrNonsense: boolean;
}

export interface Variant {
  content: DraftFields;
  hash: string;
  decision: VariantDecision;
}

export interface BuildVariantsInput {
  title: string;
  description: string;
  category: string;
  severity: string;
  timeOfDay: string;
  suggestedTitle: string;
  suggestedDescription: string;
  suggestedCategory: string;
  suggestedSeverity: string;
  suggestedTags: string[];
  aiRiskLevel: RiskLevel;
  aiReasons: string[];
  aiDetectedPeopleTargeting: boolean;
  aiDetectedPrivateIdentificationRisk: boolean;
  aiDetectedAbusiveOrInappropriateContent: boolean;
  aiDetectedSpamOrNonsense: boolean;
}

/**
 * Builds the four trusted variants with per-variant safety decisions. The AI's
 * detection flags apply only where the ORIGINAL wording is kept; variants that
 * use the AI's rewritten wording are treated as the AI's own clean text (and
 * are still gated by deterministic checks). Pure + testable.
 */
export function buildVariants(
  input: BuildVariantsInput
): Record<VariantKey, Variant> {
  const swTitle = input.suggestedTitle || input.title;
  const swDesc = input.suggestedDescription || input.description;

  const contents: Record<VariantKey, DraftFields> = {
    original: {
      title: input.title,
      description: input.description,
      category: input.category,
      severity: input.severity,
      timeOfDay: input.timeOfDay,
    },
    wording: {
      title: swTitle,
      description: swDesc,
      category: input.category,
      severity: input.severity,
      timeOfDay: input.timeOfDay,
    },
    catsev: {
      title: input.title,
      description: input.description,
      category: input.suggestedCategory,
      severity: input.suggestedSeverity,
      timeOfDay: input.timeOfDay,
    },
    all: {
      title: swTitle,
      description: swDesc,
      category: input.suggestedCategory,
      severity: input.suggestedSeverity,
      timeOfDay: input.timeOfDay,
    },
  };
  const usesSuggestedWording: Record<VariantKey, boolean> = {
    original: false,
    wording: true,
    catsev: false,
    all: true,
  };

  const out = {} as Record<VariantKey, Variant>;
  (Object.keys(contents) as VariantKey[]).forEach((key) => {
    const content = contents[key];
    const det = deterministicChecks(content.title, content.description);
    const cleanWording = usesSuggestedWording[key];
    const aiPeople = cleanWording ? false : input.aiDetectedPeopleTargeting;
    const aiPrivate =
      cleanWording ? false : input.aiDetectedPrivateIdentificationRisk;
    const aiAbusive =
      cleanWording ? false : input.aiDetectedAbusiveOrInappropriateContent;
    const aiSpam = cleanWording ? false : input.aiDetectedSpamOrNonsense;
    const aiRisk: RiskLevel = cleanWording ? "low" : input.aiRiskLevel;

    const shouldBlock =
      det.hardBlock ||
      (aiPeople && aiRisk === "high") ||
      (aiPrivate && aiRisk === "high");
    const reasons = cleanWording ?
      det.reasons :
      dedupe([...det.reasons, ...input.aiReasons], LIMITS.maxReasons);

    out[key] = {
      content,
      hash: hashDraft(content),
      decision: {
        shouldBlock,
        riskLevel: maxRisk(det.risk, aiRisk),
        moderationReasons: reasons,
        suggestedTags: input.suggestedTags,
        detectedPeopleTargeting: det.peopleTargeting || aiPeople,
        detectedPrivateIdentificationRisk:
          det.privateIdentification || aiPrivate,
        detectedAbusiveOrInappropriateContent: det.abusive || aiAbusive,
        detectedSpamOrNonsense: det.spam || aiSpam,
      },
    };
  });
  return out;
}

// --- Admin + moderation transitions -----------------------------------------

export function isAdminAuth(token: {admin?: unknown} | undefined): boolean {
  return token?.admin === true;
}

export type ModerationAction = "mark_reviewed" | "hide" | "restore";

export interface TransitionResult {
  ok: boolean;
  reportStatus?: "active" | "hidden";
  moderationStatus?: "reviewed";
}

/** Validates a moderation transition against current state. */
export function moderationTransition(
  action: ModerationAction,
  currentReportStatus: string
): TransitionResult {
  switch (action) {
    case "mark_reviewed":
      return {ok: true, moderationStatus: "reviewed"};
    case "hide":
      if (currentReportStatus === "hidden") return {ok: false};
      return {ok: true, reportStatus: "hidden"};
    case "restore":
      if (currentReportStatus !== "hidden") return {ok: false};
      return {ok: true, reportStatus: "active"};
    default:
      return {ok: false};
  }
}

// --- App-level rate limiting (NOT Gemini quota) ------------------------------

// The app's own throttle. These are distinct from the provider's free-tier
// quota — different reasons and messages are surfaced to the user.
export const RATE_COOLDOWN_MS = 8000; // 8s between reviews
export const RATE_DAILY_LIMIT = 40; // successful reviews per UTC day

export type RateReason = "AI_RATE_LIMITED" | "AI_DAILY_LIMIT";

export interface RateState {
  lastAt?: unknown;
  dayKey?: unknown;
  count?: unknown;
}

export interface RateDecision {
  allowed: boolean;
  reason?: RateReason;
  cooldownRemainingSeconds: number;
  dailyCount: number; // count for `dayKey` BEFORE this request
  dailyLimit: number;
}

/**
 * Pure rate-limit decision. `dayKey` is passed in (computed from a UTC date) so
 * this stays deterministic and testable. Counts reset when the day changes.
 */
export function evaluateRateLimit(
  state: RateState,
  opts: {nowMs: number; dayKey: string; cooldownMs: number; dailyLimit: number}
): RateDecision {
  const lastAt = typeof state.lastAt === "number" ? state.lastAt : 0;
  const todayCount =
    state.dayKey === opts.dayKey && typeof state.count === "number" ?
      state.count :
      0;

  const cooldownRemainingMs = opts.cooldownMs - (opts.nowMs - lastAt);
  if (cooldownRemainingMs > 0) {
    return {
      allowed: false,
      reason: "AI_RATE_LIMITED",
      cooldownRemainingSeconds: Math.ceil(cooldownRemainingMs / 1000),
      dailyCount: todayCount,
      dailyLimit: opts.dailyLimit,
    };
  }
  if (todayCount >= opts.dailyLimit) {
    return {
      allowed: false,
      reason: "AI_DAILY_LIMIT",
      cooldownRemainingSeconds: 0,
      dailyCount: todayCount,
      dailyLimit: opts.dailyLimit,
    };
  }
  return {
    allowed: true,
    cooldownRemainingSeconds: 0,
    dailyCount: todayCount,
    dailyLimit: opts.dailyLimit,
  };
}

/** UTC day key (YYYY-MM-DD) for daily-count bucketing. */
export function utcDayKey(nowMs: number): string {
  return new Date(nowMs).toISOString().slice(0, 10);
}
