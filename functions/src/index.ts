import {onCall, HttpsError} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";

// Backend Google Maps server key lives ONLY in a Cloud Functions secret —
// never in the app. This one key currently allows Places API (New) + Routes API.
// TODO(secret-rename): consider renaming this secret to GOOGLE_MAPS_SERVER_API_KEY
// later since it is no longer Places-only. Not migrating now to avoid churn.
const googlePlacesApiKey = defineSecret("GOOGLE_PLACES_API_KEY");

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
