import axios from "axios";
import { geocodePlace } from "./geocodeService.js";
import { haversineDistanceKm } from "./routesService.js";

// In-memory cache for place details to prevent redundant API calls
const placesCache = new Map();
const placeDetailsInFlight = new Map();
let googlePlacesNewUnavailable = false;
let googlePlacesLegacyUnavailable = false;

const isAuthorizationFailure = (error) =>
  error.response?.status === 401 || error.response?.status === 403;
const isGoogleAuthorizationResponse = (data) =>
  [401, 403].includes(data?.error?.code) ||
  ["REQUEST_DENIED", "PERMISSION_DENIED"].includes(data?.status);

const PLACE_FIELD_MASK =
  "places.id,places.displayName,places.formattedAddress,places.location,places.regularOpeningHours,places.currentOpeningHours,places.businessStatus,places.rating,places.userRatingCount,places.types,places.primaryType";

const GENERIC_TOKENS = new Set([
  "the", "of", "and", "a", "at", "in", "temple", "fort", "beach", "museum", "park", "palace",
  "garden", "gardens", "market", "road", "lake", "national", "church", "mosque", "india",
]);

const tokenize = (s) =>
  (s || "")
    .toString()
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9\s]/g, " ")
    .split(/\s+/)
    .filter(Boolean);

const SIGHTSEEING_TYPES = new Set([
  "tourist_attraction", "historical_landmark", "museum", "art_gallery", "monument", "fort",
  "national_park", "state_park", "park", "botanical_garden", "garden", "beach", "natural_feature",
  "hindu_temple", "place_of_worship", "church", "mosque", "synagogue", "buddhist_temple", "jain_temple",
  "zoo", "aquarium", "planetarium", "observation_deck", "scenic_spot", "cultural_landmark",
  "archaeological_site", "castle", "palace", "memorial", "performing_arts_theater", "amusement_park",
]);

const REJECTED_TYPES = new Set([
  "restaurant", "cafe", "coffee_shop", "bar", "bakery", "meal_takeaway", "meal_delivery",
  "fast_food_restaurant", "food_court", "ice_cream_shop",
  "lodging", "hotel", "motel", "hostel", "guest_house", "resort_hotel",
  "atm", "bank", "finance", "accounting", "insurance_agency",
  "bus_station", "bus_stop", "transit_station", "transit_depot", "train_station", "subway_station",
  "light_rail_station", "airport", "taxi_stand", "parking", "gas_station", "car_repair", "car_wash",
  "car_dealer", "car_rental",
  "route", "street_address", "intersection", "neighborhood", "sublocality", "locality",
  "administrative_area_level_1", "administrative_area_level_2", "country", "postal_code",
  "real_estate_agency", "apartment_building", "apartment_complex", "housing_complex",
  "hospital", "doctor", "dentist", "pharmacy", "medical_lab", "clinic",
  "supermarket", "grocery_or_supermarket", "convenience_store", "department_store",
  "hardware_store", "electronics_store", "furniture_store", "clothing_store", "shoe_store",
  "gym", "hair_care", "beauty_salon", "laundry", "storage", "locksmith",
]);

const OPTIONAL_TYPES = new Set([
  "shopping_mall", "market", "bridge", "promenade", "plaza", "marina",
]);

const HARD_REJECT_NAME =
  /\b(bus depot|bus stand|bus station|bus stop|metro station|railway station|airport|atm|bank branch|petrol pump|gas station|hospital|clinic|pharmacy|apartment|residences|chs|co op housing|society|corporate park|business park|it park|tech park|flyover|expressway|highway|byculla bridge|toll naka|junction|chowk)\b/;
const FOOD_HOTEL_NAME =
  /\b(restaurant|cafe|coffee|bistro|dhaba|bar &|pub|pizzeria|bakery|sweet mart|hotel|resort|hostel|inn|lodge|taj mahal palace hotel|oberoi hotel)\b/;
const PROMENADE_NAME =
  /\b(marine drive|promenade|bandstand|sea face|carter road|nariman point|sea link|causeway|chowpatty|esplanade)\b/;

export function classifyAttraction(place = {}, requestedName = "", interests = []) {
  const interestText = (interests || []).join(" ").toLowerCase();
  const wantsFood = /\b(food|dining|restaurant|cafe|culinary|street food)\b/.test(interestText);
  const wantsShopping = /\b(shopping|markets?|bazaars?|street shopping)\b/.test(interestText);

  const name = `${place.name || ""} ${requestedName || ""}`.toLowerCase();
  const rawCat = (place.category || "").toLowerCase();
  const resultType = (place.resultType || "").toLowerCase();
  const types = Array.isArray(place.types) ? place.types.map((t) => String(t).toLowerCase()) : [];
  if (place.primaryType) types.push(String(place.primaryType).toLowerCase());
  if (rawCat) rawCat.split(/[.,]/).forEach((p) => p && types.push(p.trim()));

  if (HARD_REJECT_NAME.test(name)) {
    return { tier: "rejected", category: "Infrastructure / Non-Tourist", allowed: false, reason: "non-tourist infrastructure or utility" };
  }
  if (!wantsFood && FOOD_HOTEL_NAME.test(name) && !/\b(museum|fort|palace museum|caves|temple|memorial)\b/.test(name)) {
    return { tier: "rejected", category: "Dining / Lodging", allowed: false, reason: "restaurant/cafe/hotel not requested" };
  }
  if (["city", "county", "state", "postcode"].includes(resultType) || /^(populated_place|administrative)/.test(rawCat)) {
    return { tier: "rejected", category: "Administrative Area", allowed: false, reason: "city/administrative fallback" };
  }

  const isPromenade = PROMENADE_NAME.test(name);
  const isOrdinaryRoad =
    (resultType === "street" || types.includes("route") || /\b(road|street|marg|lane|flyover|bridge|link road)\b/.test(name)) &&
    !isPromenade &&
    !/\b(caves|fort|temple|museum|park|garden|beach|gate|gateway|church|mosque|dargah|pagoda|sanctuary)\b/.test(name);
  if (isOrdinaryRoad) {
    return { tier: "rejected", category: "Road / Street", allowed: false, reason: "ordinary road or bridge" };
  }

  return classifyBySightseeingCategory({ name, rawCat, resultType, types, wantsFood, wantsShopping, isPromenade });
}

function classifyBySightseeingCategory({ name, rawCat, resultType, types, wantsFood, wantsShopping, isPromenade }) {
  const hasSightseeingType =
    types.some((t) => SIGHTSEEING_TYPES.has(t)) ||
    /^(tourism|entertainment\.(museum|culture|zoo|aquarium|planetarium)|beach|national_park|leisure\.park|religion\.place_of_worship|building\.(place_of_worship|historic)|heritage|historic)/.test(rawCat) ||
    /(cave|monument|memorial|archaeological)/.test(rawCat);
  const hasRejectedType =
    types.some((t) => REJECTED_TYPES.has(t)) ||
    /^(catering|accommodation|public_transport|service\.financial|healthcare|office|parking|residential)/.test(rawCat);
  if (hasRejectedType && !hasSightseeingType && !wantsFood) {
    return { tier: "rejected", category: "Commercial / Utility", allowed: false, reason: `rejected API category (${rawCat || types.join(",")})` };
  }

  if (/\b(fort|qila|castella|citadel)\b/.test(name) || /(fort|castle|ruines)/.test(rawCat))
    return { tier: "primary", category: "Historical Fort", allowed: true };
  if (/\b(cave|caves|lenyadri|kanheri|elephanta|mahakali|jogeshwari|mandapeshwar)\b/.test(name) || /(cave|archaeological)/.test(rawCat))
    return { tier: "primary", category: "Ancient Caves & Rock-Cut Monument", allowed: true };
  if (/\b(museum|sangrahalaya|gallery|science centre|planetarium|nehru centre|bhau daji|mani bhavan)\b/.test(name) || types.includes("museum") || types.includes("art_gallery") || /(museum|planetarium|culture)/.test(rawCat))
    return { tier: "primary", category: "Museum & Cultural Gallery", allowed: true };
  if (/\b(temple|mandir|dargah|mosque|masjid|church|basilica|cathedral|synagogue|pagoda|agiary|derasar|ashram|iskcon|siddhivinayak|mahalakshmi|babulnath|haji ali|mount mary|mumbadevi|walkeshwar)\b/.test(name) || types.includes("place_of_worship") || types.includes("hindu_temple") || /(place_of_worship|religion)/.test(rawCat))
    return { tier: "primary", category: "Temple & Spiritual Landmark", allowed: true };
  if (/\b(beach|chowpatty|juhu|versova|aksa|madh|marve|gorai|girgaon)\b/.test(name) || types.includes("beach") || rawCat.startsWith("beach"))
    return { tier: "primary", category: "Beach & Coastal Spot", allowed: true };
  if (/\b(national park|sanctuary|flamingo|mangrove|botanical|garden|gardens|park|forest|lake|spice farm|plantation|coffee estate|tea garden|hanging garden|kamala nehru|priyadarshini|five gardens|veermata jijabai|byculla zoo|taraporewala|aquarium)\b/.test(name) || types.includes("national_park") || types.includes("park") || types.includes("zoo") || types.includes("aquarium") || /^(national_park|leisure\.park|natural)/.test(rawCat))
    return { tier: "primary", category: "Park, Garden & Nature", allowed: true };
  if (/\b(gateway of india|arch|monument|memorial|asiatic society|rajabai|clock tower|victoria terminus|chhatrapati shivaji terminus|cst|csmt|flora fountain|horniman circle|banganga|dhobi ghat|khada parsi|david sassoon|amphitheatre|viewpoint|malabar hill|global vipassana)\b/.test(name) || hasSightseeingType)
    return { tier: "primary", category: "Historical Monument & Landmark", allowed: true };

  if (
    isPromenade ||
    /\b(bazaar|market|causeway|crawford|chor bazaar|zaveri|linking road|hill road|fashion street|kala ghoda)\b/.test(name) ||
    types.some((t) => OPTIONAL_TYPES.has(t)) ||
    /^commercial\.(marketplace|shopping_mall)/.test(rawCat)
  ) {
    return {
      tier: wantsShopping ? "primary" : "optional",
      category: isPromenade ? "Scenic Promenade / Landmark" : "Market & Shopping Street",
      allowed: true,
    };
  }

  const isFoodPlace =
    rawCat.startsWith("catering.restaurant") ||
    rawCat.startsWith("catering.cafe") ||
    rawCat.startsWith("catering.food_court") ||
    rawCat.startsWith("commercial.food_and_drink") ||
    types.some(
      (type) =>
        ["restaurant", "cafe", "food_court"].includes(type) ||
        /^(catering\.(restaurant|cafe|food_court)|commercial\.food_and_drink)/.test(
          type
        )
    );
  if (wantsFood && isFoodPlace) {
    return { tier: "primary", category: "Food & Dining", allowed: true };
  }

  return { tier: "rejected", category: "Unverified / Generic Place", allowed: false, reason: `unverified category (${rawCat || resultType || "none"})` };
}

/**
 * True if a Places result name plausibly refers to the requested attraction.
 * Requires >= 50% of distinctive requested tokens (city words excluded) to appear in the result name.
 */
export function namesMatch(requested, found, city = "") {
  if (!found) return false;
  const cityTokens = new Set(tokenize(city));
  const reqAll = tokenize((requested || "").split(",")[0]).filter((t) => !cityTokens.has(t));
  const foundTokens = new Set(tokenize(found));
  if (reqAll.length === 0) return true;
  const distinctive = reqAll.filter((t) => !GENERIC_TOKENS.has(t));
  const pool = distinctive.length > 0 ? distinctive : reqAll;
  const hits = pool.filter((t) => foundTokens.has(t)).length;
  return hits / pool.length >= 0.5;
}

/** True only when reliable weekly hours exist and today has no opening period. */
function isClosedToday(regularOpeningHours) {
  const periods = regularOpeningHours?.periods;
  if (!Array.isArray(periods) || periods.length === 0) return false;
  const today = new Date().getDay(); // Google: 0 = Sunday
  return !periods.some((p) => p.open && p.open.day === today);
}

/**
 * Discover real, well-reviewed attractions near a destination via Google Places text search.
 * Used to top up days when Gemini suggestions fail verification. Returns [] without a Google key.
 */
export async function discoverAttractions(
  destination,
  extraQuery = "top tourist attractions",
  max = 20,
  cityCenter = null,
  interests = []
) {
  const googleApiKey =
    process.env["GOOGLE_PLACES_API_KEY"] ||
    process.env["GOOGLE_MAPS_API_KEY"] ||
    process.env["GOOGLE_API_KEY"] ||
    process.env["GEMINI_API_KEY"];

  if (googleApiKey && !googlePlacesNewUnavailable && destination) {
    try {
      const response = await axios.post(
        "https://places.googleapis.com/v1/places:searchText",
        { textQuery: `${extraQuery} in ${destination}`, maxResultCount: Math.min(max, 20) },
        {
          headers: {
            "Content-Type": "application/json",
            "X-Goog-Api-Key": googleApiKey,
            "X-Goog-FieldMask": PLACE_FIELD_MASK,
          },
          timeout: 8000,
        }
      );
      if (isGoogleAuthorizationResponse(response.data)) {
        googlePlacesNewUnavailable = true;
      }
      const list = (response.data?.places || [])
        .filter(
          (p) =>
            p.location &&
            p.businessStatus !== "CLOSED_PERMANENTLY" &&
            (p.rating ?? 0) >= 4.0 &&
            (p.userRatingCount ?? 0) >= 100
        )
        .map((p) => {
          const item = {
            placeId: p.id,
            name: p.displayName?.text,
            lat: p.location.latitude,
            lon: p.location.longitude,
            openingHours: normalizeOpeningHours(p.regularOpeningHours),
            address: p.formattedAddress || "",
            rating: p.rating ?? null,
            userRatingCount: p.userRatingCount ?? null,
            types: p.types || [],
            primaryType: p.primaryType || "",
            closedToday: isClosedToday(p.regularOpeningHours),
            source: "google",
          };
          const cls = classifyAttraction(item, item.name, interests);
          return { ...item, category: cls.category, tier: cls.tier, allowed: cls.allowed };
        })
        .filter((p) => p.allowed && p.tier === "primary");
      if (list.length > 0) return list;
    } catch (err) {
      if (isAuthorizationFailure(err)) {
        googlePlacesNewUnavailable = true;
      }
      console.warn("Google attraction discovery error:", err.message);
    }
  }

  // Fallback: Geoapify Places API v2 around destination center
  const geoKey = process.env["GEOAPIFY_API_KEY"];
  if (geoKey && cityCenter && cityCenter.lat != null && cityCenter.lon != null) {
    try {
      const interestText = (interests || []).join(" ").toLowerCase();
      const categories = new Set([
        "tourism.sights",
        "entertainment.museum",
        "entertainment.planetarium",
        "entertainment.zoo",
        "entertainment.aquarium",
        "beach",
        "national_park",
      ]);
      if (/\b(markets?|shopping|bazaars?)\b/.test(interestText)) {
        categories.add("commercial.marketplace");
      }
      if (/\b(food|dining|restaurant|cafe|culinary|street food)\b/.test(interestText)) {
        categories.add("catering.restaurant");
        categories.add("catering.cafe");
        categories.add("commercial.food_and_drink");
      }

      const res = await axios.get("https://api.geoapify.com/v2/places", {
        params: {
          categories: [...categories].join(","),
          filter: `circle:${cityCenter.lon},${cityCenter.lat},25000`,
          limit: Math.min(max * 2, 50),
          apiKey: geoKey,
        },
        timeout: 8000,
      });
      return (res.data?.features || [])
        .map((f) => f.properties || {})
        .filter((p) => p.name && p.name.length > 3 && p.lat != null && p.lon != null && !/^(statue|memorial|column|unnamed)$/i.test(p.name.trim()))
        .map((p) => {
          const cats = Array.isArray(p.categories) ? p.categories : [];
          const item = {
            placeId: p.place_id || `${p.lat},${p.lon}`,
            name: p.name,
            lat: Number(p.lat),
            lon: Number(p.lon),
            openingHours: p.opening_hours || "check locally",
            address: p.formatted || "",
            preferredArea:
              p.suburb ||
              p.city_district ||
              p.district ||
              p.county ||
              "",
            types: cats,
            category: cats.join(","),
            closedToday: false,
            source: "geoapify",
          };
          const cls = classifyAttraction(item, item.name, interests);
          return { ...item, category: cls.category, tier: cls.tier, allowed: cls.allowed };
        })
        .filter((p) => p.allowed && p.tier === "primary");
    } catch (gErr) {
      console.warn("Geoapify attraction discovery error:", gErr.message);
    }
  }
  return [];
}

/**
 * Discover real Geoapify places in the selected starting area's reachable vicinity.
 * The controller uses these results before broad city suggestions to seed Day 1.
 */
export async function discoverAttractionsNearStart(startPoint, interests = [], max = 50) {
  const lat = Number(startPoint?.lat);
  const lon = Number(startPoint?.lon);
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) return [];

  const geoKey = process.env["GEOAPIFY_API_KEY"];
  if (!geoKey) {
    console.warn("Geoapify nearby discovery skipped: GEOAPIFY_API_KEY is not configured.");
    return [];
  }

  const interestText = (interests || []).join(" ").toLowerCase();
  const categories = new Set([
    "tourism.sights",
    "entertainment.museum",
    "entertainment.planetarium",
    "entertainment.zoo",
    "entertainment.aquarium",
    "beach",
    "national_park",
  ]);
  if (/\b(markets?|shopping|bazaars?)\b/.test(interestText)) {
    categories.add("commercial.marketplace");
  }
  if (/\b(food|dining|restaurant|cafe|culinary|street food)\b/.test(interestText)) {
    categories.add("catering.restaurant");
    categories.add("catering.cafe");
    categories.add("commercial.food_and_drink");
  }

  try {
    const response = await axios.get("https://api.geoapify.com/v2/places", {
      params: {
        categories: [...categories].join(","),
        filter: `circle:${lon},${lat},12000`,
        bias: `proximity:${lon},${lat}`,
        limit: Math.min(max, 50),
        apiKey: geoKey,
      },
      timeout: 8000,
    });

    return (response.data?.features || [])
      .map((feature) => feature.properties || {})
      .filter((place) => {
        const placeLat = Number(place.lat);
        const placeLon = Number(place.lon);
        return (
          place.name &&
          place.name.trim().length > 2 &&
          Number.isFinite(placeLat) &&
          Number.isFinite(placeLon)
        );
      })
      .map((place) => {
        const types = Array.isArray(place.categories) ? place.categories : [];
        const item = {
          placeId: place.place_id || `${place.lat},${place.lon}`,
          name: place.name.trim(),
          lat: Number(place.lat),
          lon: Number(place.lon),
          openingHours: place.opening_hours || "check locally",
          address: place.formatted || place.address_line1 || "",
          preferredArea:
            place.suburb ||
            place.city_district ||
            place.district ||
            place.county ||
            "",
          types,
          category: types.join(","),
          closedToday: false,
          source: "geoapify",
          distanceFromStartKm: haversineDistanceKm(
            lat,
            lon,
            Number(place.lat),
            Number(place.lon)
          ),
        };
        const classification = classifyAttraction(
          item,
          item.name,
          interests
        );
        return {
          ...item,
          category: classification.category,
          tier: classification.tier,
          allowed: classification.allowed,
        };
      })
      .filter((place) => place.allowed && place.tier === "primary")
      .sort((a, b) => a.distanceFromStartKm - b.distanceFromStartKm);
  } catch (error) {
    console.warn("Geoapify nearby attraction discovery error:", error.message);
    return [];
  }
}

/**
 * Normalizes opening hours into a clean, displayable string: "09:00 - 18:00"
 * or returns "check locally" if missing/unparseable.
 */
function normalizeOpeningHours(rawHours) {
  if (!rawHours) return "check locally";

  if (typeof rawHours === "string") {
    const trimmed = rawHours.trim();
    if (!trimmed || trimmed.toLowerCase().includes("null") || trimmed.toLowerCase().includes("unknown")) {
      return "check locally";
    }
    // If it's already like "09:00-18:00" or "09:00 - 18:00"
    if (/^\d{1,2}:\d{2}\s*-\s*\d{1,2}:\d{2}$/.test(trimmed)) {
      return trimmed;
    }
    // "Open 24 hours"
    if (trimmed.toLowerCase().includes("24 hour") || trimmed.toLowerCase().includes("24/7")) {
      return "Open 24 hours";
    }
    return trimmed;
  }

  // Google Places API opening hours object
  if (typeof rawHours === "object") {
    // Check weekdayDescriptions array (Google Places API v1)
    if (Array.isArray(rawHours.weekdayDescriptions) && rawHours.weekdayDescriptions.length > 0) {
      const todayIndex = (new Date().getDay() + 6) % 7; // Monday=0 in many locales, or find matching day
      const todayText = rawHours.weekdayDescriptions[todayIndex] || rawHours.weekdayDescriptions[0];
      const match = todayText.match(/\d{1,2}(?::\d{2})?\s*(?:AM|PM|am|pm)?\s*[-–—]\s*\d{1,2}(?::\d{2})?\s*(?:AM|PM|am|pm)?/i);
      if (match) return match[0];
      if (todayText.toLowerCase().includes("open 24")) return "Open 24 hours";
      if (todayText.toLowerCase().includes("closed")) return "Closed today (check locally)";
    }

    // Google Places legacy weekday_text
    if (Array.isArray(rawHours.weekday_text) && rawHours.weekday_text.length > 0) {
      const todayText = rawHours.weekday_text[(new Date().getDay() + 6) % 7] || rawHours.weekday_text[0];
      const match = todayText.match(/\d{1,2}(?::\d{2})?\s*(?:AM|PM|am|pm)?\s*[-–—]\s*\d{1,2}(?::\d{2})?\s*(?:AM|PM|am|pm)?/i);
      if (match) return match[0];
      if (todayText.toLowerCase().includes("open 24")) return "Open 24 hours";
    }

    // Check periods
    if (Array.isArray(rawHours.periods) && rawHours.periods.length > 0) {
      const period = rawHours.periods[0];
      if (period.open && period.close) {
        const openTime = period.open.time || `${period.open.hour}:${period.open.minute || "00"}`;
        const closeTime = period.close.time || `${period.close.hour}:${period.close.minute || "00"}`;
        return `${openTime} - ${closeTime}`;
      }
    }
  }

  return "check locally";
}

/**
 * Fetch verified place coordinates and real opening hours via Google Places API,
 * with graceful fallback to geocodeService and "check locally".
 */
export async function getPlaceDetails(placeName, city = "") {
  if (!placeName || typeof placeName !== "string") {
    return null;
  }

  const cacheKey = `${city.toLowerCase()}_${placeName.toLowerCase()}`.trim();
  if (placesCache.has(cacheKey)) {
    return placesCache.get(cacheKey);
  }
  if (placeDetailsInFlight.has(cacheKey)) {
    return placeDetailsInFlight.get(cacheKey);
  }

  const lookup = fetchPlaceDetails(placeName, city);
  placeDetailsInFlight.set(cacheKey, lookup);
  try {
    return await lookup;
  } finally {
    placeDetailsInFlight.delete(cacheKey);
  }
}

async function fetchPlaceDetails(placeName, city = "") {
  if (!placeName || typeof placeName !== "string") {
    return null;
  }

  const cacheKey = `${city.toLowerCase()}_${placeName.toLowerCase()}`.trim();
  if (placesCache.has(cacheKey)) {
    return placesCache.get(cacheKey);
  }

  const googleApiKey =
    process.env["GOOGLE_PLACES_API_KEY"] ||
    process.env["GOOGLE_MAPS_API_KEY"] ||
    process.env["GOOGLE_API_KEY"] ||
    process.env["GEMINI_API_KEY"];

  const queryText = city ? `${placeName}, ${city}` : placeName;

  // 1. Try Google Places API (New Text Search)
  if (googleApiKey && !googlePlacesNewUnavailable) {
    try {
      const response = await axios.post(
        "https://places.googleapis.com/v1/places:searchText",
        {
          textQuery: queryText,
          maxResultCount: 5,
        },
        {
          headers: {
            "Content-Type": "application/json",
            "X-Goog-Api-Key": googleApiKey,
            "X-Goog-FieldMask": PLACE_FIELD_MASK,
          },
          timeout: 6000,
        }
      );

      // Pick the first result whose name actually matches the request and is not closed
      const place = (response.data?.places || []).find(
        (p) =>
          p.location &&
          p.businessStatus !== "CLOSED_PERMANENTLY" &&
          namesMatch(placeName, p.displayName?.text, city)
      );
      if (place && place.location) {
        const openingHours =
          normalizeOpeningHours(place.regularOpeningHours) ||
          normalizeOpeningHours(place.currentOpeningHours) ||
          "check locally";

        const result = {
          placeId: place.id || `${place.location.latitude},${place.location.longitude}`,
          name: place.displayName?.text || placeName,
          lat: place.location.latitude,
          lon: place.location.longitude,
          openingHours: openingHours,
          address: place.formattedAddress || "",
          rating: place.rating ?? null,
          userRatingCount: place.userRatingCount ?? null,
          types: place.types || [],
          closedToday: isClosedToday(place.regularOpeningHours),
          source: "google",
        };

        placesCache.set(cacheKey, result);
        return result;
      }
    } catch (apiError) {
      if (isAuthorizationFailure(apiError)) {
        googlePlacesNewUnavailable = true;
        console.warn("Google Places Text Search is unauthorized; using fallback lookups.");
      }
      // Continue to legacy search or geocode fallback
    }

    // 2. Try Google Places Legacy Text Search
  }
  if (googleApiKey && !googlePlacesLegacyUnavailable) {
    try {
      const legacyRes = await axios.get(
        "https://maps.googleapis.com/maps/api/place/textsearch/json",
        {
          params: {
            query: queryText,
            key: googleApiKey,
          },
          timeout: 5000,
        }
      );
      if (isGoogleAuthorizationResponse(legacyRes.data)) {
        googlePlacesLegacyUnavailable = true;
      }

      const candidate = (legacyRes.data?.results || []).find(
        (c) =>
          c.geometry?.location &&
          c.business_status !== "CLOSED_PERMANENTLY" &&
          namesMatch(placeName, c.name, city)
      );
      if (candidate && candidate.geometry?.location) {
        let hours = "check locally";
        if (candidate.opening_hours) {
          hours = normalizeOpeningHours(candidate.opening_hours);
        }

        const result = {
          placeId: candidate.place_id || `${candidate.geometry.location.lat},${candidate.geometry.location.lng}`,
          name: candidate.name || placeName,
          lat: candidate.geometry.location.lat,
          lon: candidate.geometry.location.lng,
          openingHours: hours,
          address: candidate.formatted_address || "",
          rating: candidate.rating ?? null,
          userRatingCount: candidate.user_ratings_total ?? null,
          types: candidate.types || [],
          closedToday: false,
          source: "google",
        };

        placesCache.set(cacheKey, result);
        return result;
      }
    } catch (legacyErr) {
      if (isAuthorizationFailure(legacyErr)) {
        googlePlacesLegacyUnavailable = true;
        console.warn("Google Places legacy search is unauthorized; using Geoapify fallback.");
      }
      // Continue to geocode fallback
    }
  }

  // 3. Fallback to existing geocodeService (Geoapify)
  try {
    const geo = await geocodePlace(placeName, city);
    if (geo) {
      const result = {
        placeId: geo.placeId || `${geo.lat},${geo.lng ?? geo.lon}`,
        name: geo.name || placeName,
        lat: geo.lat,
        lon: geo.lng ?? geo.lon,
        openingHours: "check locally",
        address: geo.formatted || city,
        category: geo.category || "",
        resultType: geo.resultType || "",
        types: geo.category ? [geo.category] : [],
        geocodeScore: geo.score,
      };
      placesCache.set(cacheKey, result);
      return result;
    }
  } catch (geoErr) {
    // Fallback handled below
  }

  return null;
}

export async function getCityCenter(cityName) {
  if (!cityName) return null;

  const cacheKey = `city_center_${cityName.toLowerCase()}`.trim();
  if (placesCache.has(cacheKey)) {
    return placesCache.get(cacheKey);
  }

  const googleApiKey =
    process.env["GOOGLE_PLACES_API_KEY"] ||
    process.env["GOOGLE_MAPS_API_KEY"] ||
    process.env["GOOGLE_API_KEY"] ||
    process.env["GEMINI_API_KEY"];

  if (googleApiKey && !googlePlacesLegacyUnavailable) {
    try {
      const response = await axios.get(
        "https://maps.googleapis.com/maps/api/place/textsearch/json",
        {
          params: {
            query: `${cityName}, India`,
            key: googleApiKey,
          },
          timeout: 5000,
        }
      );
      if (isGoogleAuthorizationResponse(response.data)) {
        googlePlacesLegacyUnavailable = true;
      }

      const candidate = response.data?.results?.[0];
      if (candidate && candidate.geometry?.location) {
        const result = {
          name: candidate.name || cityName,
          lat: candidate.geometry.location.lat,
          lon: candidate.geometry.location.lng,
          address: candidate.formatted_address || cityName,
        };
        placesCache.set(cacheKey, result);
        return result;
      }
    } catch (error) {
      if (isAuthorizationFailure(error)) {
        googlePlacesLegacyUnavailable = true;
        console.warn("Google Places city lookup is unauthorized; using Geoapify fallback.");
      }
    }
  }

  // Fallback
  try {
    const geo = await geocodePlace(cityName, cityName);
    if (geo) {
      const result = {
        name: geo.name || cityName,
        lat: geo.lat,
        lon: geo.lng ?? geo.lon,
        address: cityName,
      };
      placesCache.set(cacheKey, result);
      return result;
    }
  } catch (_) {}

  return null;
}

/**
 * Search starting locations with Geoapify; autocomplete results include coordinates.
 */
export async function getGeoapifyStartPointSuggestions(input, destination = "") {
  const query = input?.trim();
  if (!query) return [];

  const geoKey = process.env["GEOAPIFY_API_KEY"];
  if (!geoKey) {
    const error = new Error("GEOAPIFY_API_KEY is not configured.");
    error.code = "GEOAPIFY_API_KEY_MISSING";
    throw error;
  }

  const destinationText = destination?.trim();
  const text =
    destinationText &&
    !query.toLowerCase().includes(destinationText.toLowerCase())
      ? `${query}, ${destinationText}`
      : query;

  const response = await axios.get(
    "https://api.geoapify.com/v1/geocode/autocomplete",
    {
      params: {
        text,
        limit: 5,
        filter: "countrycode:in",
        apiKey: geoKey,
      },
      timeout: 6000,
    }
  );

  const suggestions = [];
  for (const feature of response.data?.features || []) {
    const properties = feature.properties || {};
    const lat = Number(properties.lat);
    const lon = Number(properties.lon);
    const primaryText =
      properties.name ||
      properties.address_line1 ||
      properties.city ||
      properties.formatted;
    if (!primaryText || !Number.isFinite(lat) || !Number.isFinite(lon)) {
      continue;
    }

    const secondaryParts = [
      properties.city || properties.suburb || properties.county,
      properties.state,
      properties.country,
    ].filter(Boolean);

    suggestions.push({
      placeId:
        properties.place_id ||
        properties.osm_id ||
        `${lat},${lon}`,
      primaryText,
      secondaryText: [...new Set(secondaryParts)].join(", "),
      fullText: properties.formatted || primaryText,
      lat,
      lon,
    });
  }
  return suggestions;
}

/**
 * Autocomplete place predictions using Google Places API (India-biased, with session token).
 */
export async function getAutocompleteSuggestions(input, sessionToken = null, destination = "") {
  if (!input || typeof input !== "string" || input.trim().length === 0) {
    return [];
  }

  const googleApiKey =
    process.env["GOOGLE_PLACES_API_KEY"] ||
    process.env["GOOGLE_MAPS_API_KEY"] ||
    process.env["GOOGLE_API_KEY"] ||
    process.env["GEMINI_API_KEY"];

  if (!googleApiKey) {
    // Fallback to geoapify autocomplete if Google key missing
    try {
      const encoded = encodeURIComponent(input.trim());
      const geoUrl = `https://api.geoapify.com/v1/geocode/autocomplete?text=${encoded}&limit=5&filter=countrycode:in&apiKey=${process.env["GEOAPIFY_API_KEY"] || "70101d58fc2d4441a91d29558f9157bb"}`;
      const geoRes = await axios.get(geoUrl, { timeout: 4000 });
      const features = geoRes.data?.features || [];
      return features.map((f) => ({
        placeId: f.properties?.place_id || f.properties?.osm_id || `${f.properties?.lat},${f.properties?.lon}`,
        primaryText: f.properties?.name || f.properties?.city || f.properties?.formatted,
        secondaryText: [f.properties?.city, f.properties?.state, f.properties?.country].filter(Boolean).join(", "),
        fullText: f.properties?.formatted || f.properties?.name,
        lat: f.properties?.lat,
        lon: f.properties?.lon,
      }));
    } catch (_) {
      return [];
    }
  }

  try {
    const params = {
      input: input.trim(),
      key: googleApiKey,
      components: "country:in",
    };

    if (sessionToken) {
      params.sessiontoken = sessionToken;
    }

    const response = await axios.get(
      "https://maps.googleapis.com/maps/api/place/autocomplete/json",
      {
        params,
        timeout: 5000,
      }
    );

    const predictions = response.data?.predictions || [];
    return predictions.map((p) => ({
      placeId: p.place_id,
      primaryText: p.structured_formatting?.main_text || p.description,
      secondaryText: p.structured_formatting?.secondary_text || "",
      fullText: p.description,
    }));
  } catch (err) {
    console.warn("Places autocomplete error:", err.message);
    return [];
  }
}

/**
 * Fetch authoritative coordinates and details for a selected placeId
 */
export async function getPlaceDetailsById(placeId, sessionToken = null) {
  if (!placeId) return null;

  const cacheKey = `place_id_${placeId}`;
  if (placesCache.has(cacheKey)) {
    return placesCache.get(cacheKey);
  }

  const googleApiKey =
    process.env["GOOGLE_PLACES_API_KEY"] ||
    process.env["GOOGLE_MAPS_API_KEY"] ||
    process.env["GOOGLE_API_KEY"] ||
    process.env["GEMINI_API_KEY"];

  if (googleApiKey) {
    try {
      const params = {
        place_id: placeId,
        key: googleApiKey,
        fields: "name,geometry,formatted_address,opening_hours",
      };

      if (sessionToken) {
        params.sessiontoken = sessionToken;
      }

      const response = await axios.get(
        "https://maps.googleapis.com/maps/api/place/details/json",
        {
          params,
          timeout: 5000,
        }
      );

      const candidate = response.data?.result;
      if (candidate && candidate.geometry?.location) {
        let hours = "check locally";
        if (candidate.opening_hours) {
          hours = normalizeOpeningHours(candidate.opening_hours);
        }

        const result = {
          name: candidate.name,
          lat: candidate.geometry.location.lat,
          lon: candidate.geometry.location.lng,
          address: candidate.formatted_address || "",
          openingHours: hours,
        };

        placesCache.set(cacheKey, result);
        return result;
      }
    } catch (err) {
      console.warn("Place details error:", err.message);
    }
  }

  // If placeId happens to be "lat,lon" from Geoapify fallback
  if (placeId.includes(",")) {
    const [lat, lon] = placeId.split(",").map(Number);
    if (!isNaN(lat) && !isNaN(lon)) {
      return {
        name: "Selected Location",
        lat: lat,
        lon: lon,
        address: "",
        openingHours: "check locally",
      };
    }
  }

  return null;
}

/**
 * Reverse geocodes coordinates to a clean place/neighborhood name
 */
export async function reverseGeocode(lat, lon) {
  if (lat == null || lon == null) return null;

  const cacheKey = `rev_geo_${Number(lat).toFixed(4)},${Number(lon).toFixed(4)}`;
  if (placesCache.has(cacheKey)) {
    return placesCache.get(cacheKey);
  }

  const googleApiKey =
    process.env["GOOGLE_PLACES_API_KEY"] ||
    process.env["GOOGLE_MAPS_API_KEY"] ||
    process.env["GOOGLE_API_KEY"] ||
    process.env["GEMINI_API_KEY"];

  if (googleApiKey) {
    try {
      const response = await axios.get(
        "https://maps.googleapis.com/maps/api/geocode/json",
        {
          params: {
            latlng: `${lat},${lon}`,
            key: googleApiKey,
          },
          timeout: 5000,
        }
      );

      const results = response.data?.results || [];
      if (results.length > 0) {
        // Find best neighborhood or sublocality
        let bestName = results[0].formatted_address;
        for (const res of results) {
          const types = res.types || [];
          if (types.includes("sublocality") || types.includes("neighborhood") || types.includes("point_of_interest")) {
            bestName = res.formatted_address.split(",").slice(0, 2).join(",").trim();
            break;
          }
        }

        placesCache.set(cacheKey, bestName);
        return bestName;
      }
    } catch (_) {}
  }

  // Fallback to coordinates
  const fallback = `Location (${Number(lat).toFixed(3)}, ${Number(lon).toFixed(3)})`;
  placesCache.set(cacheKey, fallback);
  return fallback;
}

