import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
env = {}
env_path = root / "backend" / ".env"
if env_path.exists():
    for line in env_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, value = line.split("=", 1)
        env[name.strip()] = value.strip().strip("\"'")

url = env.get("SUPABASE_URL", "")
publishable = env.get("SUPABASE_PUBLISHABLE_KEY") or env.get("SUPABASE_ANON_KEY", "")
config = {"url": url, "publishableKey": publishable}
(root / "supabase-config.js").write_text(
    "window.__AQUAVANGUARD_SUPABASE_CONFIG__ = Object.freeze(" +
    json.dumps(config) +
    ");\n",
    encoding="utf-8",
)
