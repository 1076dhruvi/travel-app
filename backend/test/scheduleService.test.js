import assert from "node:assert/strict";
import test from "node:test";
import { calculateSchedule } from "../src/services/scheduleService.js";

test("schedule marks arrival times unknown when route durations are unavailable", () => {
  const stops = [{}, {}];
  const legs = [{ durationMinutes: 0 }, { durationMinutes: 25 }];

  calculateSchedule(stops, legs);

  assert.equal(stops[0].arrivalTime, "check locally");
  assert.equal(stops[0].leaveTime, "check locally");
  assert.equal(stops[1].arrivalTime, "check locally");
});

test("schedule uses measured route duration when available", () => {
  const stops = [{}];

  calculateSchedule(stops, [{ durationMinutes: 20 }]);

  assert.equal(stops[0].arrivalTime, "09:20");
  assert.equal(stops[0].leaveTime, "10:20");
});
