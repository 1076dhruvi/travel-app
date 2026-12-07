import assert from "node:assert/strict";
import test from "node:test";
import axios from "axios";
import {
  classifyAttraction,
  discoverAttractionsNearStart,
  getGeoapifyStartPointSuggestions,
} from "../src/services/placesService.js";

test("Geoapify start-point autocomplete returns named suggestions with coordinates", async (t) => {
  const previousKey = process.env.GEOAPIFY_API_KEY;
  process.env.GEOAPIFY_API_KEY = "test-geoapify-key";
  t.after(() => {
    if (previousKey === undefined) {
      delete process.env.GEOAPIFY_API_KEY;
    } else {
      process.env.GEOAPIFY_API_KEY = previousKey;
    }
  });

  t.mock.method(axios, "get", async (_url, options) => {
    assert.equal(options.params.text, "hotel taj, Mumbai");
    assert.equal(options.params.limit, 5);
    assert.equal(options.params.filter, "countrycode:in");
    assert.equal(options.params.apiKey, "test-geoapify-key");
    return {
      data: {
        features: [
          {
            properties: {
              place_id: "geo-place-1",
              name: "Hotel Taj",
              city: "Mumbai",
              state: "Maharashtra",
              country: "India",
              formatted: "Hotel Taj, Mumbai, Maharashtra, India",
              lat: 18.9217,
              lon: 72.8333,
            },
          },
          { properties: { name: "Missing coordinates" } },
        ],
      },
    };
  });

  const suggestions = await getGeoapifyStartPointSuggestions(
    "hotel taj",
    "Mumbai"
  );

  assert.deepEqual(suggestions, [
    {
      placeId: "geo-place-1",
      primaryText: "Hotel Taj",
      secondaryText: "Mumbai, Maharashtra, India",
      fullText: "Hotel Taj, Mumbai, Maharashtra, India",
      lat: 18.9217,
      lon: 72.8333,
    },
  ]);
});

test("Geoapify start-point autocomplete reports a missing configured key", async () => {
  const previousKey = process.env.GEOAPIFY_API_KEY;
  delete process.env.GEOAPIFY_API_KEY;

  try {
    await assert.rejects(
      getGeoapifyStartPointSuggestions("Mumbai"),
      (error) => error.code === "GEOAPIFY_API_KEY_MISSING"
    );
  } finally {
    if (previousKey !== undefined) {
      process.env.GEOAPIFY_API_KEY = previousKey;
    }
  }
});

test("nearby Geoapify discovery is centered on the selected start point and respects interests", async (t) => {
  const previousKey = process.env.GEOAPIFY_API_KEY;
  process.env.GEOAPIFY_API_KEY = "test-geoapify-key";
  t.after(() => {
    if (previousKey === undefined) {
      delete process.env.GEOAPIFY_API_KEY;
    } else {
      process.env.GEOAPIFY_API_KEY = previousKey;
    }
  });

  t.mock.method(axios, "get", async (url, options) => {
    assert.equal(url, "https://api.geoapify.com/v2/places");
    assert.equal(options.params.filter, "circle:72.8567,19.2307,12000");
    assert.equal(options.params.bias, "proximity:72.8567,19.2307");
    assert.match(options.params.categories, /commercial\.marketplace/);
    assert.match(options.params.categories, /catering\.restaurant/);
    assert.equal(options.params.apiKey, "test-geoapify-key");
    return {
      data: {
        features: [
          {
            properties: {
              place_id: "cave-1",
              name: "Mandapeshwar Caves",
              lat: 19.25,
              lon: 72.85,
              formatted: "Borivali West, Mumbai",
              categories: ["tourism.sights"],
            },
          },
          {
            properties: {
              place_id: "market-1",
              name: "Borivali Market",
              lat: 19.23,
              lon: 72.85,
              formatted: "Borivali West, Mumbai",
              categories: ["commercial.marketplace"],
            },
          },
          {
            properties: {
              place_id: "restaurant-1",
              name: "Local Restaurant",
              lat: 19.231,
              lon: 72.857,
              formatted: "Borivali West, Mumbai",
              categories: ["catering.restaurant"],
            },
          },
        ],
      },
    };
  });

  const nearby = await discoverAttractionsNearStart(
    { lat: 19.2307, lon: 72.8567 },
    ["beaches", "forts", "history", "markets", "food"]
  );

  assert.deepEqual(
    nearby.map((place) => place.name),
    ["Local Restaurant", "Borivali Market", "Mandapeshwar Caves"]
  );
  assert.equal(nearby[0].category, "Food & Dining");
  assert.equal(
    classifyAttraction(
      nearby[0],
      nearby[0].name,
      ["beaches", "forts", "history", "markets", "food"]
    ).category,
    "Food & Dining"
  );
  assert.ok(nearby.every((place) => place.distanceFromStartKm <= 12));
});
