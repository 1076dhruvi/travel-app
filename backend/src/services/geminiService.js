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
  const modelOptions = [
    {
      model: "gemini-3.1-flash-lite",
      timeout: 30000,
      generationConfig: {
        responseMimeType: "application/json",
        temperature: 0.2,
        maxOutputTokens: 4096,
      },
    },
    {
      model: "gemini-2.5-flash",
      timeout: 30000,
      generationConfig: {
        responseMimeType: "application/json",
        temperature: 0.2,
        maxOutputTokens: 4096,
      },
    },
    {
      model: "gemini-3.5-flash",
      timeout: 20000,
      generationConfig: {
        responseMimeType: "application/json",
        temperature: 0.2,
        maxOutputTokens: 4096,
      },
    },
  ];

  const prompt = `You are an expert geographical travel planner.
Create a ${days}-day travel itinerary for ${destination}.

Traveller interests: ${interests.length > 0 ? interests.join(", ") : "general sightseeing"}.
Return six distinct, real attractions per day as candidate suggestions. Each attraction may appear only once across the trip.
Prefer established places that match the traveller's interests and a balanced mix of attraction types. Avoid days dominated by one type, especially beaches.
The backend verifies place coordinates and assigns the final geographic day groups, so do not spend effort designing exact routes or day clusters.
Do NOT include generic activities or fabricate distances, travel times, or opening hours. External APIs provide those details.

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
  for (const [index, options] of modelOptions.entries()) {
    const { timeout, ...modelParams } = options;
    const model = genAI.getGenerativeModel(modelParams, { timeout });
    const attemptStartedAt = Date.now();
    try {
      const result = await model.generateContent(prompt, { timeout });
      const parsed = JSON.parse(result.response.text());
      if (parsed && Array.isArray(parsed.itinerary) && parsed.itinerary.length > 0) {
        return parsed.itinerary;
      }
      lastErr = new Error("Invalid itinerary JSON returned from Gemini.");
    } catch (e) {
      lastErr = e;
      console.warn(
        `[GEMINI] ${options.model} attempt failed (${e.status || e.code || e.name || "unknown"}).`
      );
    } finally {
      console.info(
        `[TIMING] gemini_initial_attempt_${index + 1}_ms=${Date.now() - attemptStartedAt}`
      );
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
  const requestOptions = { timeout: 45000 };
  let model;
  try {
    model = genAI.getGenerativeModel({
      model: "gemini-3.5-flash",
      generationConfig: { responseMimeType: "application/json", temperature: 0.4, maxOutputTokens: 4096 },
    }, requestOptions);
  } catch (_) {
    model = genAI.getGenerativeModel({
      model: "gemini-2.5-flash",
      generationConfig: { responseMimeType: "application/json", temperature: 0.4 },
    }, requestOptions);
  }

  const prompt = `List ${count} additional real, well-known tourist attractions in or near ${destination} that exist on Google Maps.
Traveller interests: ${interests.length > 0 ? interests.join(", ") : "general sightseeing"}.
Do NOT include any of these: ${excludeNames.slice(0, 80).join("; ") || "none"}.
Only real, currently open places. No generic activities. Do not invent places, times or distances.
Return STRICT JSON: {"attractions":[{"name":"Attraction Name, City","description":"One-line reason to visit.","bestTime":"Morning"}]}`;

  try {
    const result = await model.generateContent(prompt, requestOptions);
    const parsed = JSON.parse(result.response.text());
    return Array.isArray(parsed?.attractions) ? parsed.attractions : [];
  } catch (e) {
    console.warn("generateMoreAttractions failed:", e.message);
    return [];
  }
}