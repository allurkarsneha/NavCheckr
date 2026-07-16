import {onCall, HttpsError} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";

// Places API key lives ONLY in a Cloud Functions secret — never in the app.
const googlePlacesApiKey = defineSecret("GOOGLE_PLACES_API_KEY");

const PLACES_ENDPOINT =
  "https://places.googleapis.com/v1/places:searchText";
const MAX_QUERY_LENGTH = 120;
const MAX_RESULTS = 8;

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
        body: JSON.stringify({textQuery: query, maxResultCount: MAX_RESULTS}),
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
