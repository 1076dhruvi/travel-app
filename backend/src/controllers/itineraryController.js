import { generateItineraryPlan, generateMoreAttractions } from "../services/geminiService.js";
import { getPlaceDetails, getCityCenter, discoverAttractions } from "../services/placesService.js";
import { computeLegRoute, haversineDistanceKm } from "../services/routesService.js";
import { orderStopsByShortestPath } from "../services/clusteringOrderingService.js";
import { calculateSchedule } from "../services/scheduleService.js";
import { clusterPlacesByProximity } from "../services/clusterService.js";

export const generateItinerary = async (req, res) => {
  console.log("\n[LOG] Starting End-to-End Itinerary Generation Pipeline...");

  try {
    const {
      destination = "Mumbai",
      days = 2,
      interests = [],
      startPoint = null,
    } = req.body;

    // 1. Resolve destination city center via Places API
    const cityCenter = await getCityCenter(destination);
    const cityCenterLat = cityCenter ? Number(cityCenter.lat) : null;
    const cityCenterLon = cityCenter ? Number(cityCenter.lon) : null;

    // 2. Resolve effective start point (never use stale coordinates)
    let effectiveStart = null;
    if (startPoint && startPoint.lat != null && startPoint.lon != null && !isNaN(Number(startPoint.lat)) && !isNaN(Number(startPoint.lon))) {
      effectiveStart = {
        name: startPoint.name || "Start Location",
        lat: Number(startPoint.lat),
        lon: Number(startPoint.lon),
        departureTime: "09:00",
      };
    } else if (cityCenterLat != null && cityCenterLon != null) {
      effectiveStart = {
        name: `${destination} City Center`,
        lat: cityCenterLat,
        lon: cityCenterLon,
        departureTime: "09:00",
      };
    }

    // 3. Request Gemini for place names & attraction selection
    console.log(`[LOG] Requesting Gemini day attractions for ${destination} (${days} days)...`);
    const geminiDayPlans = await generateItineraryPlan(destination, days, interests);

    // 4. Verify candidates through Places API, dedupe trip-wide, then top up until every day can have MIN_PER_DAY
    console.log(`[LOG] Resolving attractions with Places API Text Search & deduping trip-wide...`);
    const MIN_PER_DAY = 5;
    const MAX_PER_DAY = 6;
    const target = days * MIN_PER_DAY;
    const tripUsedPlaceIds = new Set();
    const tripUsedNames = new Set();
    const rejectedNames = new Set();
    const allVerifiedPlaces = [];

    const normKey = (s) => (s || "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();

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
      if (tripUsedPlaceIds.has(placeIdKey) || tripUsedNames.has(normName) || tripUsedPlaceIds.has(coordKey)) {
        console.log(`[DEDUPE] Dropping duplicate: ${placeInfo.name || attr.name}`);
        return false;
      }
      tripUsedPlaceIds.add(placeIdKey);
      tripUsedPlaceIds.add(coordKey);
      tripUsedNames.add(normName);
      allVerifiedPlaces.push({
        placeId: placeIdKey,
        name: placeInfo.name || attr.name,
        description: attr.description || "",
        bestTime: attr.bestTime || "Morning",
        openingHours: placeInfo.openingHours || "check locally",
        lat: pLat,
        lon: pLon,
        preferredTheme: dayData.theme || "",
        preferredArea: dayData.area || "",
      });
      return true;
    };

    const verifyAttractions = async (attractions, dayData = {}) => {
      for (const attr of attractions) {
        if (!attr || !attr.name) continue;
        try {
          const placeInfo = await getPlaceDetails(attr.name, destination);
          if (!acceptPlace(placeInfo, attr, dayData)) rejectedNames.add(attr.name);
        } catch (pErr) {
          rejectedNames.add(attr.name);
          console.warn(`Places API lookup error for ${attr.name}:`, pErr.message);
        }
      }
    };

    for (const dayData of geminiDayPlans) {
      await verifyAttractions(dayData.attractions || [], dayData);
    }
    console.log(`[LOG] Verified ${allVerifiedPlaces.length}/${target} needed after initial Gemini pass.`);

    // Top-up round 1: ask Gemini for more, excluding everything already used or rejected
    for (let round = 0; round < 2 && allVerifiedPlaces.length < target + days; round++) {
      const need = target + days - allVerifiedPlaces.length;
      const more = await generateMoreAttractions(
        destination,
        Math.max(need * 2, 8),
        [...allVerifiedPlaces.map((p) => p.name), ...rejectedNames],
        interests
      );
      if (more.length === 0) break;
      await verifyAttractions(more);
    }

    // Top-up round 2: Places discovery (real, rated >= 4.0 with >= 100 reviews)
    if (allVerifiedPlaces.length < target) {
      for (const q of ["top tourist attractions", "historic landmarks and monuments", "popular parks museums and viewpoints"]) {
        if (allVerifiedPlaces.length >= target + days) break;
        const found = await discoverAttractions(destination, q, 20);
        for (const f of found) {
          acceptPlace(f, { name: f.name, description: "Highly rated local attraction", bestTime: "Morning" });
        }
      }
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

    // 5. Cluster by lat/lng (distance threshold ~5 km).
    // Each day = one cluster, each place belongs to exactly one cluster.
    // Museum goes only in the South Mumbai (Fort/Kala Ghoda/Colaba) day.
    const clusters = clusterPlacesByProximity(allVerifiedPlaces, days, destination);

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
        c.forEach((p, i) => { if (distTo(p, cen) > distTo(c[far], cen)) far = i; });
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
          const d = cen ? distTo(p, cen) : 0;
          if (!best || d < best.d) best = { s, i, d };
        });
        if (best && s.arr === leftovers) break; // prefer unused leftovers
      }
      if (!best) break;
      target0.push(best.s.arr.splice(best.i, 1)[0]);
    }
    // Fill remaining space up to MAX_PER_DAY from leftovers by nearest day
    for (const p of leftovers.splice(0)) {
      let bi = -1, bd = Infinity;
      clusters.forEach((c, i) => {
        if (c.length >= MAX_PER_DAY) return;
        const d = distTo(p, centroidOf(c));
        if (d < bd) { bd = d; bi = i; }
      });
      if (bi >= 0) clusters[bi].push(p);
    }

    const enrichedDays = [];

    // 6. Process each clustered day
    for (let dayIndex = 0; dayIndex < days; dayIndex++) {
      const dayNum = dayIndex + 1;
      const clusterPlaces = clusters[dayIndex] || [];
      const geminiDayMeta = geminiDayPlans[dayIndex] || {};

      console.log(`[LOG] Processing Clustered Day ${dayNum} (${clusterPlaces.length} attractions)...`);

      // Set day label on each place
      const dayPlaces = clusterPlaces.map((p) => ({
        ...p,
        dayNumber: dayNum,
        day: `Day ${dayNum}`,
      }));

      // 6a. Re-order stops by shortest path from effectiveStart
      const orderedStops = orderStopsByShortestPath(effectiveStart, dayPlaces);
      orderedStops.forEach((stop, idx) => {
        stop.stopNumber = idx + 1;
      });

      // 6b. Compute real legs using Google Routes API
      // Leg 0: startPoint -> stop 1
      // Leg i: stop i-1 -> stop i
      const legs = [];
      let totalMeters = 0;
      let totalSeconds = 0;

      for (let i = 0; i < orderedStops.length; i++) {
        const fromPlace = i === 0 ? effectiveStart : orderedStops[i - 1];
        const toPlace = orderedStops[i];

        if (fromPlace && toPlace) {
          try {
            const leg = await computeLegRoute(fromPlace, toPlace);
            if (leg) {
              legs.push(leg);
              totalMeters += leg.distanceMeters || 0;
              totalSeconds += leg.durationSeconds || 0;
            }
          } catch (legErr) {
            console.warn(`Leg computation failed for stop ${i + 1}:`, legErr.message);
          }
        }
      }

      // 6c. Calculate schedule conforming to opening hours
      calculateSchedule(orderedStops, legs, "09:00");

      // 6d. Day Totals
      const totalKm = (totalMeters / 1000).toFixed(1);
      const totalTransitMins = Math.round(totalSeconds / 60);

      // Determine area name from places or fallback to Gemini theme
      const areaName = geminiDayMeta.area || (orderedStops.length > 0 ? orderedStops[0].name.split(",")[0] : `Cluster ${dayNum}`);

      enrichedDays.push({
        day: dayNum,
        theme: geminiDayMeta.theme || `Day ${dayNum} Sightseeing`,
        area: areaName,
        totalStops: orderedStops.length,
        totalKm: `${totalKm} km`,
        totalTransitMinutes: totalTransitMins,
        totalTransitTime: `${totalTransitMins} min`,
        startPoint: effectiveStart,
        attractions: orderedStops,
        legs: legs,
      });
    }

    console.log("[SUCCESS] Complete Itinerary Generated Successfully with Multi-mode Legs!");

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
