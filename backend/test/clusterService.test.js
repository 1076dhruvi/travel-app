import assert from "node:assert/strict";
import test from "node:test";
import {
  categoryBalancePenalty,
  clusterPlacesByProximity,
  getPlanningCategory,
} from "../src/services/clusterService.js";
import { haversineDistanceKm } from "../src/services/routesService.js";

test("category-aware grouping distributes nearby beaches across days", () => {
  const places = [
    { name: "Beach One", category: "Beach & Coastal Spot", lat: 15.5, lon: 73.8 },
    { name: "Beach Two", category: "Beach & Coastal Spot", lat: 15.5, lon: 73.8 },
    { name: "Beach Three", category: "Beach & Coastal Spot", lat: 15.5, lon: 73.8 },
    { name: "Beach Four", category: "Beach & Coastal Spot", lat: 15.5, lon: 73.8 },
    { name: "Old Fort", category: "Historical Fort", lat: 15.5, lon: 73.8 },
    { name: "Local Market", category: "Market & Shopping Street", lat: 15.5, lon: 73.8 },
  ];

  const clusters = clusterPlacesByProximity(places, 2, "Goa");
  const beachCounts = clusters.map(
    (cluster) => cluster.filter((place) => getPlanningCategory(place) === "coastal").length
  );

  assert.deepEqual(beachCounts, [2, 2]);
  assert.equal(clusters.flat().length, places.length);
  assert.equal(new Set(clusters.flat().map((place) => place.name)).size, places.length);
});

test("category balancing applies a bounded soft penalty to repeated beaches", () => {
  const beaches = [
    { name: "Beach A", category: "Beach & Coastal Spot", lat: 15.5, lon: 73.8 },
    { name: "Beach B", category: "Beach & Coastal Spot", lat: 15.5, lon: 73.8 },
  ];
  const candidate = {
    name: "Beach C",
    category: "Beach & Coastal Spot",
    lat: 15.5,
    lon: 73.8,
  };

  assert.equal(categoryBalancePenalty(candidate, beaches), 4);
});

test("category balancing discourages adding multiple food stops to one day", () => {
  const foods = [{ name: "Local Restaurant", category: "Food & Dining" }];
  const candidate = { name: "Another Restaurant", category: "Food & Dining" };

  assert.equal(categoryBalancePenalty(candidate, foods), 4);
});

test("three-day Goa grouping keeps north, central, and south attractions compact", () => {
  const places = [
    { name: "Aguada Fort", category: "Historical Fort", lat: 15.492, lon: 73.773 },
    { name: "Sahakari Spice Farm", category: "Park, Garden & Nature", lat: 15.408, lon: 74.002 },
    { name: "Palolem Beach", category: "Beach & Coastal Spot", lat: 15.010, lon: 74.023 },
    { name: "Basilica of Bom Jesus", category: "Historical Monument & Landmark", lat: 15.501, lon: 73.912 },
    { name: "Shanta Durga Temple", category: "Temple & Spiritual Landmark", lat: 15.408, lon: 73.978 },
    { name: "Cabo de Rama Fort", category: "Historical Fort", lat: 15.082, lon: 73.919 },
    { name: "Candolim Beach", category: "Beach & Coastal Spot", lat: 15.516, lon: 73.762 },
    { name: "Goa Chitra Museum", category: "Museum & Cultural Gallery", lat: 15.265, lon: 73.930 },
    { name: "Colva Beach", category: "Beach & Coastal Spot", lat: 15.279, lon: 73.922 },
    { name: "Museum of Goa", category: "Museum & Cultural Gallery", lat: 15.520, lon: 73.850 },
    { name: "Ponda Market", category: "Market & Shopping Street", lat: 15.402, lon: 74.015 },
    { name: "Benaulim Beach", category: "Beach & Coastal Spot", lat: 15.264, lon: 73.917 },
    { name: "Fontainhas", category: "Historical Monument & Landmark", lat: 15.497, lon: 73.829 },
    { name: "Reis Magos Fort", category: "Historical Fort", lat: 15.505, lon: 73.806 },
    { name: "Ponda Temple", category: "Temple & Spiritual Landmark", lat: 15.410, lon: 73.990 },
    { name: "Margao Municipal Market", category: "Market & Shopping Street", lat: 15.270, lon: 74.000 },
    { name: "Anjuna Beach", category: "Beach & Coastal Spot", lat: 15.573, lon: 73.741 },
    { name: "South Goa Fort", category: "Historical Fort", lat: 15.240, lon: 73.950 },
  ];

  const clusters = clusterPlacesByProximity(places, 3, "Goa");
  const maximumSpreads = clusters.map((cluster) => {
    let maximum = 0;
    for (const first of cluster) {
      for (const second of cluster) {
        maximum = Math.max(
          maximum,
          haversineDistanceKm(first.lat, first.lon, second.lat, second.lon)
        );
      }
    }
    return maximum;
  });

  assert.equal(clusters.flat().length, places.length);
  assert.ok(maximumSpreads.every((spread) => spread < 35), maximumSpreads.join(", "));
});

test("Mumbai day one is anchored near Borivali and later days move toward South Mumbai", () => {
  const startPoint = { lat: 19.2307, lon: 72.8567 };
  const places = [
    { name: "Mandapeshwar Caves", category: "Ancient Caves & Rock-Cut Monument", lat: 19.25, lon: 72.85 },
    { name: "Sanjay Gandhi National Park", category: "Park, Garden & Nature", lat: 19.25, lon: 72.91 },
    { name: "Gorai Beach", category: "Beach & Coastal Spot", lat: 19.24, lon: 72.79 },
    { name: "Kanheri Caves", category: "Ancient Caves & Rock-Cut Monument", lat: 19.20, lon: 72.91 },
    { name: "Borivali Market", category: "Market & Shopping Street", lat: 19.23, lon: 72.85 },
    { name: "Madh Fort", category: "Historical Fort", lat: 19.14, lon: 72.80 },
    { name: "Aksa Beach", category: "Beach & Coastal Spot", lat: 19.17, lon: 72.80 },
    { name: "Juhu Beach", category: "Beach & Coastal Spot", lat: 19.11, lon: 72.83 },
    { name: "Bandra Fort", category: "Historical Fort", lat: 19.04, lon: 72.82 },
    { name: "Bandra Market", category: "Market & Shopping Street", lat: 19.06, lon: 72.83 },
    { name: "Haji Ali Dargah", category: "Temple & Spiritual Landmark", lat: 18.98, lon: 72.81 },
    { name: "CSMT", category: "Historical Monument & Landmark", lat: 18.94, lon: 72.84 },
    { name: "Crawford Market", category: "Market & Shopping Street", lat: 18.95, lon: 72.83 },
    { name: "Gateway of India", category: "Historical Monument & Landmark", lat: 18.92, lon: 72.83 },
    { name: "Chhatrapati Shivaji Maharaj Vastu Sangrahalaya", category: "Museum & Cultural Gallery", lat: 18.93, lon: 72.83 },
  ];

  const clusters = clusterPlacesByProximity(
    places,
    3,
    "Mumbai",
    startPoint
  );
  const dayOneCenter = {
    lat: clusters[0].reduce((sum, place) => sum + place.lat, 0) / clusters[0].length,
    lon: clusters[0].reduce((sum, place) => sum + place.lon, 0) / clusters[0].length,
  };
  const dayOneStartDistance = haversineDistanceKm(
    startPoint.lat,
    startPoint.lon,
    dayOneCenter.lat,
    dayOneCenter.lon
  );
  const laterDayDistances = clusters.slice(1).map((cluster) => {
    const center = {
      lat: cluster.reduce((sum, place) => sum + place.lat, 0) / cluster.length,
      lon: cluster.reduce((sum, place) => sum + place.lon, 0) / cluster.length,
    };
    return haversineDistanceKm(
      startPoint.lat,
      startPoint.lon,
      center.lat,
      center.lon
    );
  });
  const maximumDaySpreads = clusters.map((cluster) => {
    let maximum = 0;
    for (const first of cluster) {
      for (const second of cluster) {
        maximum = Math.max(
          maximum,
          haversineDistanceKm(first.lat, first.lon, second.lat, second.lon)
        );
      }
    }
    return maximum;
  });

  assert.ok(dayOneStartDistance < 8, `Day 1 center is ${dayOneStartDistance.toFixed(1)} km from start`);
  assert.ok(
    clusters[0].some((place) => place.name === "Mandapeshwar Caves") &&
      clusters[0].some((place) => place.name === "Borivali Market"),
    "Day 1 should contain Borivali-area attractions"
  );
  assert.ok(
    laterDayDistances.every((distance) => distance > dayOneStartDistance),
    `Later day distances: ${laterDayDistances.join(", ")} km`
  );
  assert.ok(
    maximumDaySpreads.every((spread) => spread < 15),
    `Day spreads: ${maximumDaySpreads.join(", ")} km`
  );
  assert.equal(clusters.flat().length, places.length);
});
