import {HttpsError, FunctionsErrorCode} from "firebase-functions/v2/https";
import * as logger from "firebase-functions/logger";
import {GoogleGenAI, Type} from "@google/genai";
import {
  GEMINI_MODEL,
  CATEGORY_IDS,
  SEVERITY_IDS,
  RISK_IDS,
  LIMITS,
  asString,
  oneOf,
  sanitizeTags,
  dedupe,
  RiskLevel,
} from "./moderation";

const TIMEOUT_MS = 12000;

/** Draft fields sent to the model — NEVER uid/email/coords/photos/device. */
export interface DraftInput {
  title: string;
  description: string;
  category: string;
  severity: string;
  timeOfDay?: string;
}

/** Validated model review (never returned raw). */
export interface AiReview {
  riskLevel: RiskLevel;
  moderationReasons: string[];
  suggestedTitle: string;
  suggestedDescription: string;
  suggestedCategory: string;
  suggestedSeverity: string;
  suggestedTags: string[];
  detectedPeopleTargeting: boolean;
  detectedPrivateIdentificationRisk: boolean;
  detectedAbusiveOrInappropriateContent: boolean;
  detectedSpamOrNonsense: boolean;
}

const SYSTEM_PROMPT = `You are a trust & safety reviewer for NavCheckr, an app for
CONDITION-BASED pedestrian safety and accessibility reports about PLACES, never people.
Allowed: poor lighting, blocked sidewalk, broken pavement, dangerous crossing,
construction, unsafe waiting area, accessibility issue, isolated bus stop, flooding,
positive/safe area, well-lit route.
NOT allowed: targeting or describing a specific person, private identification
(names, contact info, license plates), harassment, abusive language, slurs, spam,
nonsense, or unsupported accusations.
Rewrite unsafe wording into neutral, place/condition-based language WITHOUT inventing
facts the user did not state. If information is missing, keep suggestions generic.
Return ONLY compact JSON matching the schema. Do not add commentary.`;

function buildPrompt(d: DraftInput): string {
  return [
    `Title: ${d.title}`,
    `Description: ${d.description}`,
    `Selected category: ${d.category}`,
    `Selected severity: ${d.severity}`,
    `Time of day: ${d.timeOfDay ?? "unknown"}`,
  ].join("\n");
}

const RESPONSE_SCHEMA = {
  type: Type.OBJECT,
  properties: {
    riskLevel: {type: Type.STRING, enum: [...RISK_IDS]},
    moderationReasons: {type: Type.ARRAY, items: {type: Type.STRING}},
    suggestedTitle: {type: Type.STRING},
    suggestedDescription: {type: Type.STRING},
    suggestedCategory: {type: Type.STRING, enum: [...CATEGORY_IDS]},
    suggestedSeverity: {type: Type.STRING, enum: [...SEVERITY_IDS]},
    suggestedTags: {type: Type.ARRAY, items: {type: Type.STRING}},
    detectedPeopleTargeting: {type: Type.BOOLEAN},
    detectedPrivateIdentificationRisk: {type: Type.BOOLEAN},
    detectedAbusiveOrInappropriateContent: {type: Type.BOOLEAN},
    detectedSpamOrNonsense: {type: Type.BOOLEAN},
  },
  required: [
    "riskLevel",
    "suggestedTitle",
    "suggestedDescription",
    "suggestedCategory",
    "suggestedSeverity",
    "detectedPeopleTargeting",
    "detectedPrivateIdentificationRisk",
    "detectedAbusiveOrInappropriateContent",
    "detectedSpamOrNonsense",
  ],
};

export type GeminiErrorCategory =
  | "quota"
  | "invalid_key"
  | "api_disabled"
  | "permission_denied"
  | "model_unavailable"
  | "invalid_request"
  | "timeout"
  | "network"
  | "server"
  | "unknown";

export interface GeminiErrorInfo {
  category: GeminiErrorCategory;
  httpStatus?: number;
  apiStatus?: string;
  reason?: string;
}

/** Extracts ONLY structured fields — never matches free-text substrings. */
function extractErrorInfo(err: unknown): {
  httpStatus?: number;
  apiStatus?: string;
  reason?: string;
  name?: string;
} {
  const e = (err ?? {}) as {
    status?: unknown;
    name?: unknown;
    message?: unknown;
  };
  let httpStatus = typeof e.status === "number" ? e.status : undefined;
  const name = typeof e.name === "string" ? e.name : undefined;
  let apiStatus: string | undefined;
  let reason: string | undefined;

  // @google/genai ApiError.message is JSON.stringify({error:{code,status,...}}).
  if (typeof e.message === "string") {
    const start = e.message.indexOf("{");
    const end = e.message.lastIndexOf("}");
    if (start !== -1 && end > start) {
      try {
        const parsed = JSON.parse(e.message.slice(start, end + 1)) as {
          error?: {
            code?: unknown;
            status?: unknown;
            details?: Array<{reason?: unknown}>;
          };
        };
        const inner = parsed.error;
        if (inner) {
          if (typeof inner.status === "string") apiStatus = inner.status;
          if (httpStatus === undefined && typeof inner.code === "number") {
            httpStatus = inner.code;
          }
          if (Array.isArray(inner.details)) {
            for (const d of inner.details) {
              if (typeof d?.reason === "string") {
                reason = d.reason;
                break;
              }
            }
          }
        }
      } catch {
        // Not JSON — ignore. Never classify from raw text.
      }
    }
  }
  return {httpStatus, apiStatus, reason, name};
}

/**
 * Classifies a Gemini SDK error from STRUCTURED fields only. Quota is detected
 * solely from HTTP 429 or the structured API status RESOURCE_EXHAUSTED — never
 * from message substrings (so "generateContent" is not misread as a rate/quota
 * error). Exported for testing.
 */
export function classifyGeminiError(err: unknown): GeminiErrorInfo {
  const {httpStatus, apiStatus, reason, name} = extractErrorInfo(err);
  const base = {httpStatus, apiStatus, reason};

  if (name === "AbortError") return {category: "timeout", ...base};

  // Quota: structured signals only.
  if (httpStatus === 429 || apiStatus === "RESOURCE_EXHAUSTED") {
    return {category: "quota", ...base};
  }
  // Specific reasons take priority over generic status codes.
  if (reason === "API_KEY_INVALID") return {category: "invalid_key", ...base};
  if (reason === "SERVICE_DISABLED") return {category: "api_disabled", ...base};

  if (httpStatus === 401) return {category: "invalid_key", ...base};
  if (httpStatus === 403 || apiStatus === "PERMISSION_DENIED") {
    return {category: "permission_denied", ...base};
  }
  if (httpStatus === 404 || apiStatus === "NOT_FOUND") {
    return {category: "model_unavailable", ...base};
  }
  if (
    httpStatus === 400 ||
    apiStatus === "INVALID_ARGUMENT" ||
    apiStatus === "FAILED_PRECONDITION"
  ) {
    return {category: "invalid_request", ...base};
  }
  if (typeof httpStatus === "number" && httpStatus >= 500) {
    return {category: "server", ...base};
  }
  if (httpStatus === undefined) return {category: "network", ...base};
  return {category: "unknown", ...base};
}

/** Maps a category to a typed callable error code + safe user message. */
function mapCategory(
  category: GeminiErrorCategory
): {code: FunctionsErrorCode; message: string; reason?: string} {
  switch (category) {
    case "quota":
      return {
        code: "resource-exhausted",
        message: "Free AI review quota reached. Please try again later.",
        reason: "AI_QUOTA_EXCEEDED",
      };
    case "invalid_key":
    case "api_disabled":
    case "permission_denied":
      return {
        code: "internal",
        message: "AI review is not configured yet. Please try again later.",
      };
    case "invalid_request":
      return {
        code: "internal",
        message: "AI review could not process this report.",
      };
    case "model_unavailable":
    case "timeout":
    case "network":
    case "server":
    default:
      return {
        code: "unavailable",
        message: "AI review is temporarily unavailable. Please try again.",
      };
  }
}

/**
 * Calls Gemini via the official @google/genai SDK and returns a strictly-
 * validated review. Uses the free-tier gemini-3.1-flash-lite model with a
 * structured response schema, an abort-based timeout, and typed errors.
 */
export async function reviewWithGemini(
  apiKey: string,
  draft: DraftInput
): Promise<AiReview> {
  const ai = new GoogleGenAI({apiKey});
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), TIMEOUT_MS);

  let text: string;
  try {
    const result = await ai.models.generateContent({
      model: GEMINI_MODEL,
      contents: buildPrompt(draft),
      config: {
        systemInstruction: SYSTEM_PROMPT,
        temperature: 0.2,
        maxOutputTokens: 600,
        responseMimeType: "application/json",
        responseSchema: RESPONSE_SCHEMA,
        abortSignal: controller.signal,
      },
    });
    text = result.text ?? "";
  } catch (err) {
    const info = classifyGeminiError(err);
    // Safe log: category + status + model only. Never the key, prompt, report
    // text, raw provider response, UID, or any personal data.
    logger.error("gemini_review_failed", {
      category: info.category,
      httpStatus: info.httpStatus ?? null,
      apiStatus: info.apiStatus ?? null,
      reason: info.reason ?? null,
      model: GEMINI_MODEL,
    });
    const mapped = mapCategory(info.category);
    throw new HttpsError(
      mapped.code,
      mapped.message,
      mapped.reason ? {reason: mapped.reason} : undefined
    );
  } finally {
    clearTimeout(timeout);
  }

  return parseAndValidate(text);
}

/** Parses model JSON and validates every field. Exported for testing. */
export function parseAndValidate(text: string): AiReview {
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    throw new HttpsError("internal", "Malformed AI review output.");
  }
  if (typeof raw !== "object" || raw === null) {
    throw new HttpsError("internal", "Malformed AI review output.");
  }
  const o = raw as Record<string, unknown>;

  const reasons = Array.isArray(o.moderationReasons) ?
    dedupe(
      o.moderationReasons
        .filter((r): r is string => typeof r === "string")
        .map((r) => r.slice(0, LIMITS.reason)),
      LIMITS.maxReasons
    ) :
    [];

  return {
    riskLevel: oneOf(o.riskLevel, RISK_IDS, "low"),
    moderationReasons: reasons,
    suggestedTitle: asString(o.suggestedTitle, LIMITS.title).trim(),
    suggestedDescription: asString(o.suggestedDescription, LIMITS.description)
      .trim(),
    suggestedCategory: oneOf(o.suggestedCategory, CATEGORY_IDS, "other"),
    suggestedSeverity: oneOf(o.suggestedSeverity, SEVERITY_IDS, "low"),
    suggestedTags: sanitizeTags(o.suggestedTags),
    detectedPeopleTargeting: o.detectedPeopleTargeting === true,
    detectedPrivateIdentificationRisk:
      o.detectedPrivateIdentificationRisk === true,
    detectedAbusiveOrInappropriateContent:
      o.detectedAbusiveOrInappropriateContent === true,
    detectedSpamOrNonsense: o.detectedSpamOrNonsense === true,
  };
}
