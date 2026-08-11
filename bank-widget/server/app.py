"""Bank balance proxy for the iOS widget.

Talks to Plaid, caches balances, and serves them to the widget over a
single secret-protected endpoint. Deployed as its own Railway service
(root directory: bank-widget/server).

Required environment variables:
  PLAID_CLIENT_ID  - from dashboard.plaid.com
  PLAID_SECRET     - from dashboard.plaid.com (matches PLAID_ENV)
  PROXY_SECRET     - any long random string; shared with the widget
Optional:
  PLAID_ENV        - "production" (default) or "sandbox"
  DATA_DIR         - where the Plaid access token + balance cache are stored
                     (attach a Railway volume here; defaults to ./data)
  CACHE_TTL_SECONDS- how long cached balances are served (default 4 hours)
  PLAID_ACCESS_TOKEN - optional override; if set, used instead of the
                     token file (lets you keep the token in Railway env
                     vars instead of a volume)
"""

import json
import os
import secrets
import time
from datetime import datetime, timezone
from functools import wraps
from pathlib import Path

from zoneinfo import ZoneInfo

import requests
from flask import Flask, Response, abort, jsonify, render_template, request

app = Flask(__name__)

PLAID_ENV = os.environ.get("PLAID_ENV", "production")
PLAID_BASE = f"https://{PLAID_ENV}.plaid.com"
PLAID_CLIENT_ID = os.environ.get("PLAID_CLIENT_ID", "")
PLAID_SECRET = os.environ.get("PLAID_SECRET", "")
PROXY_SECRET = os.environ.get("PROXY_SECRET", "")
CACHE_TTL = int(os.environ.get("CACHE_TTL_SECONDS", str(4 * 3600)))
LOCAL_TZ = ZoneInfo(os.environ.get("TIMEZONE", "America/Chicago"))

DATA_DIR = Path(os.environ.get("DATA_DIR", Path(__file__).parent / "data"))
TOKEN_FILE = DATA_DIR / "plaid_token.json"
CACHE_FILE = DATA_DIR / "balances_cache.json"


def require_secret(fn):
    @wraps(fn)
    def wrapper(*args, **kwargs):
        if not PROXY_SECRET:
            abort(503, description="Server not configured: PROXY_SECRET is unset")
        supplied = request.args.get("key") or request.headers.get("X-Api-Key", "")
        if not secrets.compare_digest(supplied, PROXY_SECRET):
            abort(401, description="Missing or wrong key")
        return fn(*args, **kwargs)

    return wrapper


def plaid_post(path, payload):
    payload = {"client_id": PLAID_CLIENT_ID, "secret": PLAID_SECRET, **payload}
    resp = requests.post(f"{PLAID_BASE}{path}", json=payload, timeout=30)
    if resp.status_code != 200:
        try:
            err = resp.json()
        except ValueError:
            err = {"error_message": resp.text[:500]}
        abort(502, description=f"Plaid error on {path}: {err.get('error_code', '')} {err.get('error_message', '')}")
    return resp.json()


def load_access_token():
    env_token = os.environ.get("PLAID_ACCESS_TOKEN")
    if env_token:
        return env_token
    if TOKEN_FILE.exists():
        return json.loads(TOKEN_FILE.read_text()).get("access_token")
    return None


def save_access_token(access_token, item_id):
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    TOKEN_FILE.write_text(json.dumps({
        "access_token": access_token,
        "item_id": item_id,
        "linked_at": datetime.now(timezone.utc).isoformat(),
    }))


def load_cache():
    if CACHE_FILE.exists():
        return json.loads(CACHE_FILE.read_text())
    return None


def save_cache(data):
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    CACHE_FILE.write_text(json.dumps(data))


def fetch_balances_from_plaid(access_token):
    data = plaid_post("/accounts/balance/get", {"access_token": access_token})
    accounts = []
    for acct in data.get("accounts", []):
        balances = acct.get("balances", {})
        accounts.append({
            "name": acct.get("official_name") or acct.get("name", "Account"),
            "mask": acct.get("mask", ""),
            "type": acct.get("type", ""),
            "subtype": acct.get("subtype", ""),
            "available": balances.get("available"),
            "current": balances.get("current"),
            "currency": balances.get("iso_currency_code") or "USD",
        })
    return {
        "accounts": accounts,
        "fetched_at": datetime.now(timezone.utc).isoformat(),
        "fetched_at_epoch": time.time(),
    }


@app.route("/")
def index():
    return {"service": "bank-balance-proxy", "linked": load_access_token() is not None}


@app.route("/health")
def health():
    return {"status": "healthy"}


@app.route("/link")
@require_secret
def link_page():
    """One-time page where you log into Avadian via Plaid Link."""
    return render_template("link.html", key=request.args.get("key", ""))


@app.route("/api/create_link_token", methods=["POST"])
@require_secret
def create_link_token():
    # Empty products array = Balance-only Item (no per-month product fees).
    data = plaid_post("/link/token/create", {
        "client_name": "Balance Widget",
        "language": "en",
        "country_codes": ["US"],
        "user": {"client_user_id": "personal-widget-user"},
        "products": [],
    })
    return {"link_token": data["link_token"]}


@app.route("/api/exchange", methods=["POST"])
@require_secret
def exchange():
    public_token = (request.json or {}).get("public_token")
    if not public_token:
        abort(400, description="Missing public_token")
    data = plaid_post("/item/public_token/exchange", {"public_token": public_token})
    save_access_token(data["access_token"], data.get("item_id", ""))
    # Warm the cache immediately so the widget has data right away.
    save_cache(fetch_balances_from_plaid(data["access_token"]))
    return {"status": "linked"}


def as_text(data):
    """Plain-text rendering for Apple Shortcuts / Siri."""
    lines = []
    for acct in data["accounts"]:
        bal = acct.get("available")
        if bal is None:
            bal = acct.get("current")
        amount = f"${bal:,.2f}" if bal is not None else "—"
        mask = f" ••{acct['mask']}" if acct.get("mask") else ""
        lines.append(f"{acct['name']}{mask}: {amount}")
    fetched = datetime.fromtimestamp(data["fetched_at_epoch"], LOCAL_TZ)
    lines.append(f"Updated {fetched.strftime('%-I:%M %p, %b %-d')}")
    return "\n".join(lines) + "\n"


@app.route("/balances")
@require_secret
def balances():
    wants_text = request.args.get("format") == "text"
    access_token = load_access_token()
    if not access_token:
        if wants_text:
            return Response("Not linked yet - visit /link on the server\n",
                            status=409, content_type="text/plain; charset=utf-8")
        return jsonify({"error": "not_linked", "message": "Visit /link?key=... to connect your bank"}), 409

    force_fresh = request.args.get("fresh") == "1"
    cache = load_cache()
    if cache and not force_fresh and time.time() - cache.get("fetched_at_epoch", 0) < CACHE_TTL:
        data, cached = cache, True
    else:
        data, cached = fetch_balances_from_plaid(access_token), False
        save_cache(data)

    if wants_text:
        return Response(as_text(data), content_type="text/plain; charset=utf-8")
    return jsonify({**data, "cached": cached})


@app.errorhandler(401)
@app.errorhandler(400)
@app.errorhandler(409)
@app.errorhandler(502)
@app.errorhandler(503)
def json_error(err):
    return jsonify({"error": err.name, "message": err.description}), err.code


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 8081)))
