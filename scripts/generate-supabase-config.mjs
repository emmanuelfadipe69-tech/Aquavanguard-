import fs from "node:fs";
import path from "node:path";

function readEnv(filePath) {
  if (!fs.existsSync(filePath)) return {};
  const values = {};
  for (const line of fs.readFileSync(filePath, "utf8").split(/\r?\n/)) {
    const match = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$/);
    if (!match) continue;
    values[match[1]] = match[2].trim().replace(/^["']|["']$/g, "");
  }
  return values;
}

const rootEnv = readEnv(path.resolve(".env"));
const backendEnv = readEnv(path.resolve("backend/.env"));
const url = process.env.SUPABASE_URL || rootEnv.SUPABASE_URL || backendEnv.SUPABASE_URL || "";
const publishableKey =
  process.env.SUPABASE_PUBLISHABLE_KEY ||
  process.env.SUPABASE_ANON_KEY ||
  rootEnv.SUPABASE_PUBLISHABLE_KEY ||
  rootEnv.SUPABASE_ANON_KEY ||
  backendEnv.SUPABASE_PUBLISHABLE_KEY ||
  backendEnv.SUPABASE_ANON_KEY ||
  "";
const googleMapsApiKey =
  process.env.GOOGLE_MAPS_API_KEY ||
  rootEnv.GOOGLE_MAPS_API_KEY ||
  backendEnv.GOOGLE_MAPS_API_KEY ||
  "";

  console.log("Google Maps key available:", Boolean(googleMapsApiKey));

const supabaseConfig = {
  url,
  publishableKey
};

const googleMapsConfig = { apiKey: googleMapsApiKey };
console.log("ENV CHECK:", {
  supabaseUrl: Boolean(url),
  supabaseKey: Boolean(publishableKey),
  googleMapsKey: Boolean(googleMapsApiKey)
});

fs.writeFileSync(
  path.resolve("supabase-config.js"),
  `window.__AQUAVANGUARD_SUPABASE_CONFIG__ = Object.freeze(${JSON.stringify(supabaseConfig)});\n`,
  "utf8"
);
fs.writeFileSync(
  path.resolve("google-maps-runtime-config.js"),
  `window.__AQUAVANGUARD_GOOGLE_MAPS_CONFIG__ = Object.freeze(${JSON.stringify(googleMapsConfig)});\n`,
  "utf8"
);
