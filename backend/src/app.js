import express from "express";
import cors from "cors";
import itineraryRoutes from "./routes/itineraryRoutes.js";
import routingRoutes from "./routes/routingRoutes.js";
import placesRoutes from "./routes/placesRoutes.js";

const app = express();

app.use(cors());

app.use(express.json());

app.use("/api/itinerary", itineraryRoutes);
app.use("/api/routing", routingRoutes);
app.use("/api/places", placesRoutes);

app.get(["/health", "/api/health"], (req, res) => {
  res.json({ status: "OK", timestamp: new Date() });
});

app.use((req, res) => {
  res.status(404).json({ error: "Route not found" });
});

app.use((err, req, res, next) => {
  console.error("Server Error:", err);
  res.status(500).json({ error: err.message || "Internal Server Error" });
});

export default app;