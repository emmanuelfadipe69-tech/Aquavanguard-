import os
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
def read_env(path):
    values = {}
    if not path.exists():
        return values
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, value = line.split("=", 1)
        values[name.strip()] = value.strip().strip("\"'")
    return values


root_env = read_env(root / ".env")
backend_env = read_env(root / "backend" / ".env")


def setting(name, *aliases):
    for key in (name,) + aliases:
        value = os.environ.get(key) or root_env.get(key) or backend_env.get(key)
        if value:
            return value
    return ""


supabase_config = {
    "url": setting("SUPABASE_URL"),
    "publishableKey": setting("SUPABASE_PUBLISHABLE_KEY", "SUPABASE_ANON_KEY"),
}
google_maps_config = {"apiKey": setting("GOOGLE_MAPS_API_KEY")}
output = (
    "window.__AQUAVANGUARD_SUPABASE_CONFIG__ = Object.freeze(" +
    json.dumps(supabase_config) +
    ");\n"
)
(root / "supabase-config.js").write_text(
    output,
    encoding="utf-8",
)
(root / "google-maps-runtime-config.js").write_text(
    "window.__AQUAVANGUARD_GOOGLE_MAPS_CONFIG__ = Object.freeze(" +
    json.dumps(google_maps_config) +
    ");\n",
    encoding="utf-8",
)
