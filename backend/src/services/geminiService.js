import { GoogleGenerativeAI } from "@google/generative-ai";

/**
 * Invokes Gemini ONLY for geographic clustering and attraction selection.
 * Returns strict JSON with day groups and one-line reasons.
 * Real times, distances, routes, and opening hours come from external APIs, NOT Gemini.
 */
export async function generateItineraryPlan(destination, days = 2, interests = []) {
  const apiKey = process.env["GEMINI_API_KEY"];
  if (!apiKey) {
    throw new Error("GEMINI_API_KEY is not configured in backend environment.");
  }

  const genAI = new GoogleGenerativeAI(apiKey);

  // Use fast, modern Gemini flash model
  let model;
  try {
    model = genAI.getGenerativeModel({
      model: "gemini-3.5-flash-lite",
      generationConfig: {
        responseMimeType: "application/json",
        temperature: 0.2,
        maxOutputTokens: 8192,
      },
    });
  } catch (mErr) {
    model = genAI.getGenerativeModel({
      model: "gemini-1.5-flash",
      generationConfig: {
        responseMimeType: "application/json",
        temperature: 0.2,
      },
    });
  }

  const mumbaiCuratedContext = "";

  const prompt = `You are an expert geographical travel planner.
Create a ${days}-day travel itinerary for ${destination}.

Traveller interests: ${interests.length > 0 ? interests.join(", ") : "general sightseeing"}.
${mumbaiCuratedContext}
TRIP-WIDE PLACE UNIQUENESS & INTEGRITY (MANDATORY):
1. EACH ATTRACTION OR PLACE MAY APPEAR AT MOST ONCE ACROSS THE ENTIRE ${days}-DAY TRIP.
2. Absolutely NO attraction may repeat across multiple days. Every single place must be unique.
3. Return real, verifiable, distinct place names found on Google Maps.
4. Cluster places strictly by proximity so each day covers ONE distinct geographic neighbourhood or area (within ~5 km radius).
5. NO area or neighbourhood may repeat on another day.
6. Include EXACTLY 7 real, well-known tourist attractions per day (extras are used as backups if some fail verification). Every day MUST have 7.
7. Do NOT include generic activities like "Food Tour", "Shopping Walk", "Sunset Cruise".
8. Do NOT fabricate arrival/leave times, travel distances, durations, or opening hours. External APIs will fetch them.

FOR EACH ATTRACTION, provide ONLY:
- "name": Official Google Maps name with city (e.g. "Mattancherry Palace, Kochi")
- "description": A single concise one-line reason to visit.
- "bestTime": Best time of day ("Morning", "Afternoon", "Evening", or "Sunset")

Return STRICT JSON matching this schema:
{
  "itinerary": [
    {
      "day": 1,
      "theme": "Theme of the day",
      "area": "Specific neighbourhood or district name",
      "attractions": [
        {
          "name": "Attraction Name, City",
          "description": "One-line factual reason to visit.",
          "bestTime": "Morning"
        }
      ]
    }
  ]
}`;

  let lastErr;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const result = await model.generateContent(prompt);
      const parsed = JSON.parse(result.response.text());
      if (parsed && Array.isArray(parsed.itinerary) && parsed.itinerary.length > 0) {
        return parsed.itinerary;
      }
      lastErr = new Error("Invalid itinerary JSON returned from Gemini.");
    } catch (e) {
      lastErr = e;
    }
  }
  throw lastErr;
}

/**
 * Asks Gemini for additional real attractions, excluding names already used/rejected.
 * Returns a flat array of { name, description, bestTime }.
 */
export async function generateMoreAttractions(destination, count, excludeNames = [], interests = []) {
  const apiKey = process.env["GEMINI_API_KEY"];
  if (!apiKey) return [];
  const genAI = new GoogleGenerativeAI(apiKey);
  let model;
  try {
    model = genAI.getGenerativeModel({
      model: "gemini-3.5-flash-lite",
      generationConfig: { responseMimeType: "application/json", temperature: 0.4, maxOutputTokens: 4096 },
    });
  } catch (_) {
    model = genAI.getGenerativeModel({
      model: "gemini-1.5-flash",
      generationConfig: { responseMimeType: "application/json", temperature: 0.4 },
    });
  }

  const prompt = `List ${count} additional real, well-known tourist attractions in or near ${destination} that exist on Google Maps.
Traveller interests: ${interests.length > 0 ? interests.join(", ") : "general sightseeing"}.
Do NOT include any of these: ${excludeNames.slice(0, 80).join("; ") || "none"}.
Only real, currently open places. No generic activities. Do not invent places, times or distances.
Return STRICT JSON: {"attractions":[{"name":"Attraction Name, City","description":"One-line reason to visit.","bestTime":"Morning"}]}`;

  try {
    const result = await model.generateContent(prompt);
    const parsed = JSON.parse(result.response.text());
    return Array.isArray(parsed?.attractions) ? parsed.attractions : [];
  } catch (e) {
    console.warn("generateMoreAttractions failed:", e.message);
    return [];
  }
}