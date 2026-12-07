import { generateItineraryPlan, generateMoreAttractions } from "../services/geminiService.js";
import {
  classifyAttraction,
  discoverAttractions,
  discoverAttractionsNearStart,
  getCityCenter,
  getPlaceDetails,
} from "../services/placesService.js";
import { computeLegRoute, haversineDistanceKm } from "../services/routesService.js";
import { orderStopsByShortestPath } from "../services/clusteringOrderingService.js";
import { calculateSchedule } from "../services/scheduleService.js";
import {
  categoryBalancePenalty,
  clusterPlacesByProximity,
} from "../services/clusterService.js";

async function measure(label, operation) {
  const startedAt = Date.now();
  try {
    return await operation();
  } finally {
    console.info(`[TIMING] ${label}_ms=${Date.now() - startedAt}`);
  }
}

function isTransientGeminiFailure(error) {
  const status = Number(error.status || error.statusCode);
  return (
    status === 429 ||
    status >= 500 ||
    error.name === "AbortError" ||
    /timed out|timeout|aborted/i.test(error.message || "")
  );
}

async function mapWithConcurrency(items, concurrency, mapper) {
  const results = new Array(items.length);
  let nextIndex = 0;

  const workers = Array.from(
    { length: Math.min(concurrency, items.length) },
    async () => {
      while (nextIndex < items.length) {
        const index = nextIndex++;
        results[index] = await mapper(items[index], index);
      }
    }
  );

  await Promise.all(workers);
  return results;
}

export const generateItinerary = async (req, res) => {
  const generationStartedAt = Date.now();
  console.log("\n[LOG] Starting End-to-End Itinerary Generation Pipeline...");

  try {
    const {
      destination = "Mumbai",
      days = 2,
      interests = [],
      startPoint = null,
    } = req.body;

    const selectedStart =
      startPoint &&
      startPoint.lat != null &&
      startPoint.lon != null &&
      Number.isFinite(Number(startPoint.lat)) &&
      Number.isFinite(Number(startPoint.lon))
        ? {
            name: startPoint.name || "Start Location",
            lat: Number(startPoint.lat),
            lon: Number(startPoint.lon),
            departureTime: "09:00",
          }
        : null;

    // Start-area discovery, city lookup, and Gemini suggestions are independent.
    console.log(`[LOG] Requesting Gemini day attractions for ${destination} (${days} days)...`);
    let geminiPlanUnavailable = false;
    const [cityCenter, geminiDayPlans, nearbyStartAttractions] = await Promise.all([
      measure("city_center", () => getCityCenter(destination)),
      measure("gemini_initial", async () => {
        try {
          return await generateItineraryPlan(destination, days, interests);
        } catch (error) {
          if (!isTransientGeminiFailure(error)) throw error;
          geminiPlanUnavailable = true;
          console.warn(
            "[GEMINI] Planning temporarily unavailable; continuing with verified Places discovery."
          );
          return [];
        }
      }),
      selectedStart
        ? measure("places_startpoint_discovery", () =>
            discoverAttractionsNearStart(selectedStart, interests)
          )
        : Promise.resolve([]),
    ]);
    const cityCenterLat = cityCenter ? Number(cityCenter.lat) : null;
    const cityCenterLon = cityCenter ? Number(cityCenter.lon) : null;

    // 2. Resolve effective start point (never use stale coordinates)
    let effectiveStart = selectedStart;
    if (!effectiveStart && cityCenterLat != null && cityCenterLon != null) {
      effectiveStart = {
        name: `${destination} City Center`,
        lat: cityCenterLat,
        lon: cityCenterLon,
        departureTime: "09:00",
      };
    }

    // 4. Verify candidates through Places API, dedupe trip-wide, then top up to the daily minimum.
    console.log(`[LOG] Resolving attractions with Places API Text Search & deduping trip-wide...`);
    const MIN_PER_DAY = 5;
    const MAX_PER_DAY = 6;
    const target = days * MIN_PER_DAY;
    const tripUsedPlaceIds = new Set();
    const tripUsedNames = new Set();
    const rejectedNames = new Set();
    const tripUsedCoordinates = [];
    const allVerifiedPlaces = [];
    const placeDetailsPromises = new Map();

    const normKey = (s) => (s || "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
    const lookupPlaceDetails = (name) => {
      const key = normKey(name);
      if (!placeDetailsPromises.has(key)) {
        placeDetailsPromises.set(key, getPlaceDetails(name, destination));
      }
      return placeDetailsPromises.get(key);
    };

    const acceptPlace = (placeInfo, attr, dayData = {}) => {
      if (!placeInfo || placeInfo.lat == null || placeInfo.lon == null) return false;
      const pLat = Number(placeInfo.lat);
      const pLon = Number(placeInfo.lon);
      if (isNaN(pLat) || isNaN(pLon)) return false;

      if (placeInfo.closedToday) {
        console.log(`[HOURS] Skipping ${placeInfo.name}: closed on the current weekday per Places data`);
        return false;
      }
      if (cityCenterLat != null && cityCenterLon != null) {
        const d = haversineDistanceKm(cityCenterLat, cityCenterLon, pLat, pLon);
        if (d > 50) {
          console.warn(`[SANITY CHECK] Dropping ${placeInfo.name}: ${d.toFixed(1)} km from ${destination} center`);
          return false;
        }
      }
      const placeIdKey = placeInfo.placeId || `${pLat.toFixed(4)},${pLon.toFixed(4)}`;
      const normName = normKey(placeInfo.name || attr.name);
      const coordKey = `${pLat.toFixed(3)},${pLon.toFixed(3)}`;
      const nearbyDuplicate = tripUsedCoordinates.some(
        (coordinate) =>
          haversineDistanceKm(
            coordinate.lat,
            coordinate.lon,
            pLat,
            pLon
          ) < 0.15
      );
      if (
        tripUsedPlaceIds.has(placeIdKey) ||
        tripUsedNames.has(normName) ||
        tripUsedPlaceIds.has(coordKey) ||
        nearbyDuplicate
      ) {
        console.log(`[DEDUPE] Dropping duplicate: ${placeInfo.name || attr.name}`);
        return false;
      }
      const classification = classifyAttraction(placeInfo, attr.name, interests);
      if (!classification.allowed) {
        return false;
      }
      tripUsedPlaceIds.add(placeIdKey);
      tripUsedPlaceIds.add(coordKey);
      tripUsedNames.add(normName);
      tripUsedCoordinates.push({ lat: pLat, lon: pLon });
      allVerifiedPlaces.push({
        placeId: placeIdKey,
        name: placeInfo.name || attr.name,
        description: attr.description || "",
        bestTime: attr.bestTime || "Morning",
        openingHours: placeInfo.openingHours || "check locally",
        address: placeInfo.address || attr.name || "",
        lat: pLat,
        lon: pLon,
        category: classification.category || placeInfo.category || attr.category,
        types: placeInfo.types || attr.types || [],
        preferredTheme: dayData.theme || "",
        preferredArea: dayData.area || placeInfo.preferredArea || "",
      });
      return true;
    };

    if (effectiveStart && nearbyStartAttractions.length > 0) {
      const remaining = [...nearbyStartAttractions];
      const prioritizedNearby = [];
      const nearbyLimit = Math.min(12, Math.max(8, days * 2));
      while (
        remaining.length > 0 &&
        prioritizedNearby.length < nearbyLimit
      ) {
        let bestIndex = 0;
        let bestScore = Infinity;
        for (let i = 0; i < remaining.length; i++) {
          const place = remaining[i];
          const distance = haversineDistanceKm(
            effectiveStart.lat,
            effectiveStart.lon,
            place.lat,
            place.lon
          );
          const score =
            distance + categoryBalancePenalty(place, prioritizedNearby) * 2;
          if (score < bestScore) {
            bestScore = score;
            bestIndex = i;
          }
        }
        prioritizedNearby.push(remaining.splice(bestIndex, 1)[0]);
      }

      await measure("places_startpoint_acceptance", async () => {
        for (const place of prioritizedNearby) {
          acceptPlace(place, {
            name: place.name,
            description: "",
            bestTime: "Morning",
            area: place.preferredArea || "",
          });
        }
      });
      console.log(
        `[LOG] Prioritized ${allVerifiedPlaces.length} verified attractions near ${effectiveStart.name}.`
      );
    }

    const verifyCandidateEntries = async (entries) => {
      const candidates = entries.filter(({ attr }) => attr && attr.name);
      const verified = await mapWithConcurrency(candidates, 4, async ({ attr, dayData }) => {
        try {
          return { attr, dayData, placeInfo: await lookupPlaceDetails(attr.name) };
        } catch (pErr) {
          console.warn(`Places API lookup error for ${attr.name}:`, pErr.message);
          return { attr, dayData, placeInfo: null };
        }
      });

      // Apply results in source order so trip-wide deduplication remains deterministic.
      for (const { attr, dayData, placeInfo } of verified) {
        if (!acceptPlace(placeInfo, attr, dayData)) rejectedNames.add(attr.name);
      }
    };
    const verifyAttractions = (attractions, dayData = {}) =>
      verifyCandidateEntries(attractions.map((attr) => ({ attr, dayData })));

    await measure("places_initial_verification", async () => {
      const entries = geminiDayPlans.flatMap((dayData) =>
        (dayData.attractions || []).map((attr) => ({ attr, dayData }))
      );
      await verifyCandidateEntries(entries);
    });
    console.log(`[LOG] Verified ${allVerifiedPlaces.length}/${target} needed after initial Gemini pass.`);

    // Top-up round 1: ask Gemini for more, excluding everything already used or rejected
    await measure("gemini_topup_and_verification", async () => {
      if (geminiPlanUnavailable) return;
      for (let round = 0; round < 2 && allVerifiedPlaces.length < target; round++) {
        const need = target - allVerifiedPlaces.length;
        const more = await measure("gemini_topup", () =>
          generateMoreAttractions(
            destination,
            Math.max(need * 2, 8),
            [...allVerifiedPlaces.map((p) => p.name), ...rejectedNames],
            interests
          )
        );
        if (more.length === 0) break;
        await measure("places_topup_verification", () => verifyAttractions(more));
      }
    });

    // Top-up round 2: Places discovery (real, rated >= 4.0 with >= 100 reviews)
    if (allVerifiedPlaces.length < target) {
      await measure("places_discovery", async () => {
        for (const q of ["top tourist attractions", "historic landmarks and monuments", "popular parks museums and viewpoints"]) {
          if (allVerifiedPlaces.length >= target) break;
          const found = await discoverAttractions(
            destination,
            q,
            20,
            cityCenter,
            interests
          );
          for (const f of found) {
            acceptPlace(f, { name: f.name, description: "Highly rated local attraction", bestTime: "Morning" });
          }
        }
      });
    }

    console.log(`[LOG] Successfully verified ${allVerifiedPlaces.length} unique attractions for ${days} days.`);
    const shortfall = Math.max(0, target - allVerifiedPlaces.length);
    if (shortfall > 0) {
      console.warn(`[WARN] Only ${allVerifiedPlaces.length} verified attractions available; need ${target} for ${MIN_PER_DAY}/day.`);
    }

    // If effectiveStart wasn't set, fallback to first verified place
    if (!effectiveStart && allVerifiedPlaces.length > 0) {
      effectiveStart = {
        name: `${allVerifiedPlaces[0].name} (Start)`,
        lat: allVerifiedPlaces[0].lat,
        lon: allVerifiedPlaces[0].lon,
        departureTime: "09:00",
      };
    }

    // Anchor the first geographic cluster at the selected origin. Keep each
    // attraction in one area group and order later days by area-to-area proximity.
    const groupingStartedAt = Date.now();
    const clusters = clusterPlacesByProximity(
      allVerifiedPlaces,
      days,
      destination,
      effectiveStart
    );

    // 5b. Balance clusters: each day gets MIN_PER_DAY..MAX_PER_DAY, moving the nearest places between days
    const centroidOf = (arr) => ({
      lat: arr.reduce((s, p) => s + p.lat, 0) / (arr.length || 1),
      lon: arr.reduce((s, p) => s + p.lon, 0) / (arr.length || 1),
    });
    const distTo = (p, c) => haversineDistanceKm(p.lat, p.lon, c.lat, c.lon);
    while (clusters.length < days) clusters.push([]);
    const leftovers = [];
    for (const c of clusters) {
      while (c.length > MAX_PER_DAY) {
        const cen = centroidOf(c);
        let far = 0;
        let removalScore = -Infinity;
        c.forEach((p, i) => {
          const score = distTo(p, cen) + categoryBalancePenalty(p, c);
          if (score > removalScore) {
            removalScore = score;
            far = i;
          }
        });
        leftovers.push(c.splice(far, 1)[0]);
      }
    }
    for (let guard = 0; guard < 500; guard++) {
      const needy = clusters.findIndex((c) => c.length < MIN_PER_DAY);
      if (needy === -1) break;
      const target0 = clusters[needy];
      const cen = target0.length ? centroidOf(target0) : null;
      // Candidate sources: leftovers first, then clusters with spare (> MIN_PER_DAY)
      const sources = [{ arr: leftovers }, ...clusters.filter((c, i) => i !== needy && c.length > MIN_PER_DAY).map((arr) => ({ arr }))];
      let best = null;
      for (const s of sources) {
        s.arr.forEach((p, i) => {
          const distance = cen ? distTo(p, cen) : 0;
          const score = distance + categoryBalancePenalty(p, target0);
          if (!best || score < best.score) best = { s, i, score };
        });
      }
      if (!best) break;
      target0.push(best.s.arr.splice(best.i, 1)[0]);
    }
    // Fill remaining space up to MAX_PER_DAY from leftovers by nearest day
    for (const p of leftovers.splice(0)) {
      let bi = -1, bd = Infinity;
      clusters.forEach((c, i) => {
        if (c.length >= MAX_PER_DAY) return;
        const score = distTo(p, centroidOf(c)) + categoryBalancePenalty(p, c);
        if (score < bd) { bd = score; bi = i; }
      });
      if (bi >= 0) clusters[bi].push(p);
    }
    console.info(`[TIMING] grouping_ms=${Date.now() - groupingStartedAt}`);

    const routingStartedAt = Date.now();

    // Two days route concurrently while per-day leg requests stay sequential.
    const enrichedDays = await mapWithConcurrency(
      Array.from({ length: days }, (_, dayIndex) => dayIndex),
      2,
      async (dayIndex) => {
      const dayNum = dayIndex + 1;
      const clusterPlaces = clusters[dayIndex] || [];

      console.log(`[LOG] Processing Clustered Day ${dayNum} (${clusterPlaces.length} attractions)...`);

      // Set day label on each place
      const dayPlaces = clusterPlaces.map((p) => ({
        ...p,
        dayNumber: dayNum,
        day: `Day ${dayNum}`,
      }));

      // 6a. Order stops by geographic proximity from the day's start point.
      const orderedStops = orderStopsByShortestPath(effectiveStart, dayPlaces);
      orderedStops.forEach((stop, idx) => {
        stop.stopNumber = idx + 1;
      });

      // 6b. Compute real road/transit legs using existing routing integrations.
      // Leg 0: startPoint -> stop 1
      // Leg i: stop i-1 -> stop i
      const legs = [];
      let totalMeters = 0;
      let totalSeconds = 0;

      const routeResults = await mapWithConcurrency(orderedStops, 1, async (toPlace, i) => {
        const fromPlace = i === 0 ? effectiveStart : orderedStops[i - 1];

        if (fromPlace && toPlace) {
          try {
            return await computeLegRoute(fromPlace, toPlace);
          } catch (legErr) {
            console.warn(`Leg computation failed for stop ${i + 1}:`, legErr.message);
          }
        }
        return null;
      });

      for (const leg of routeResults) {
        if (!leg) continue;
        legs.push(leg);
        totalMeters += leg.distanceMeters || 0;
        totalSeconds += leg.durationSeconds || 0;
      }

      // 6c. Calculate schedule conforming to opening hours
      calculateSchedule(orderedStops, legs, "09:00");

      // 6d. Day Totals
      const hasUnknownRouteMetrics = routeResults.some(
        (leg) => !leg || !(leg.distanceMeters > 0) || !(leg.durationSeconds > 0)
      );
      const totalKm = hasUnknownRouteMetrics
        ? "check locally"
        : `${(totalMeters / 1000).toFixed(1)} km`;
      const totalTransitMins = hasUnknownRouteMetrics
        ? null
        : Math.round(totalSeconds / 60);

      const mostCommon = (values) => {
        const counts = new Map();
        for (const value of values.filter(Boolean)) {
          counts.set(value, (counts.get(value) || 0) + 1);
        }
        return [...counts.entries()].sort((a, b) => b[1] - a[1])[0]?.[0];
      };
      const localityFromAddress = (place) => {
        const parts = (place.address || "")
          .split(",")
          .map((part) => part.trim())
          .filter(Boolean);
        const placeName = (place.name || "").toLowerCase();
        return (
          place.preferredArea ||
          parts.find(
            (part) =>
              part.toLowerCase() !== placeName &&
              !/\b(road|street|marg|lane|rd)\b/i.test(part)
          ) ||
          ""
        );
      };
      const areaName =
        mostCommon(orderedStops.map(localityFromAddress)) || destination;
      const preferredTheme = mostCommon(
        orderedStops.map((place) => place.preferredTheme)
      );
      const theme = preferredTheme || `Day ${dayNum} Sightseeing`;

      return {
        day: dayNum,
        theme,
        area: areaName,
        totalStops: orderedStops.length,
        totalKm,
        totalTransitMinutes: totalTransitMins,
        totalTransitTime:
          totalTransitMins == null ? "check locally" : `${totalTransitMins} min`,
        startPoint: effectiveStart,
        attractions: orderedStops,
        legs: legs,
      };
      }
    );
    console.info(`[TIMING] routing_and_scheduling_ms=${Date.now() - routingStartedAt}`);

    console.log("[SUCCESS] Complete Itinerary Generated Successfully with Multi-mode Legs!");
    console.info(`[TIMING] generation_total_ms=${Date.now() - generationStartedAt}`);

    return res.json({
      success: true,
      destination: destination,
      days: days,
      startPoint: effectiveStart,
      itinerary: enrichedDays,
      minPerDayMet: enrichedDays.every((d) => d.totalStops >= MIN_PER_DAY),
      attractionsPerDay: enrichedDays.map((d) => d.totalStops),
    });
  } catch (error) {
    console.error("[ITINERARY GENERATION ERROR]:", error.message);
    return res.status(500).json({
      success: false,
      error: error.message || "Failed to generate refined itinerary",
    });
  }
};
