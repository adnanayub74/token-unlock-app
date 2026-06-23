import copy
import json
import math
import os
import time
import threading
import hashlib
import html
import re
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import date, datetime, timedelta
from email.utils import parsedate_to_datetime
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import quote_plus
import xml.etree.ElementTree as ET

import requests
import uvicorn
from fastapi import BackgroundTasks, FastAPI, HTTPException, Query, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.routing import APIRoute
from pydantic import BaseModel


# ============================================================
# CONFIG
# ============================================================

APP_VERSION = "8.3.0-cmc-first-hybrid"
APP_TODAY_OVERRIDE = os.getenv("APP_TODAY", "").strip()  # optional: YYYY-MM-DD
APP_TOKEN_LIMIT = 1000

PRICE_TTL = int(os.getenv("PRICE_TTL", "300"))  # 5 minutes live price cache, safer for CoinGecko free limits
TOP_TTL = int(os.getenv("TOP_TTL", "900"))      # 15 minutes top-1000 cache to avoid 429 and slow UI
CHART_TTL = int(os.getenv("CHART_TTL", "300"))
DASHBOARD_TTL = int(os.getenv("DASHBOARD_TTL", "300"))
UNLOCK_ENDPOINT_TTL = int(os.getenv("UNLOCK_ENDPOINT_TTL", "600"))  # aligned with Flutter 10-min cache for /with-unlocks and /calendar
CHART_PARALLEL_CANDIDATES = int(os.getenv("CHART_PARALLEL_CANDIDATES", "3"))

EXTERNAL_API_TIMEOUT = int(os.getenv("EXTERNAL_API_TIMEOUT", "8"))
COINGECKO_TIMEOUT = int(os.getenv("COINGECKO_TIMEOUT", str(EXTERNAL_API_TIMEOUT)))
DEFAULT_EVENT_LIMIT = int(os.getenv("DEFAULT_EVENT_LIMIT", "10"))
PAGE_DEFAULT_SIZE = int(os.getenv("PAGE_DEFAULT_SIZE", "10"))
PRICE_MAP_TTL = int(os.getenv("PRICE_MAP_TTL", "5"))
AUTO_PRICE_REFRESH = os.getenv("AUTO_PRICE_REFRESH", "false").strip().lower() in {"1", "true", "yes", "on"}

# Startup fetch mode:
# skip       = do not fetch CoinGecko top 1000 on startup
# background = start API immediately, fetch top 1000 in a background thread
# blocking   = fetch top 1000 before API becomes ready
STARTUP_FETCH_MODE = os.getenv("STARTUP_FETCH_MODE", "background").strip().lower()
if STARTUP_FETCH_MODE not in {"skip", "background", "blocking"}:
    STARTUP_FETCH_MODE = "background"

# Search cache can live longer than price cache because it is mainly identity/list data.
SEARCH_TTL = int(os.getenv("SEARCH_TTL", "3600"))

BASE_DIR = Path(__file__).resolve().parent


def load_dotenv_file(path: Path) -> None:
    """Tiny .env loader so VPS can read NEWS_API_KEY / CoinGecko keys without extra packages."""
    try:
        if not path.exists():
            return
        for line in path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if k and k not in os.environ:
                os.environ[k] = v
    except Exception as exc:
        print(f"Could not load .env file: {exc}")


load_dotenv_file(BASE_DIR / ".env")

# --- External API Keys (fill in to enable) ---
# // API KEY CONFIG
NEWS_API_KEY = os.getenv("NEWS_API_KEY", "").strip()  # newsdata.io free tier key (optional, fallback only)
# // API KEY CONFIG
FEAR_GREED_API = os.getenv("FEAR_GREED_API", "https://api.alternative.me/fng/").strip()  # no key needed
# // API KEY CONFIG
NEWS_PRIMARY_API = os.getenv("NEWS_PRIMARY_API", "https://cryptocurrency.cv/api/v1/news").strip()  # no key needed
# // API KEY CONFIG
_cache_dir_env = os.getenv("CACHE_DIR", "./cache").strip() or "./cache"  # local file cache folder
CACHE_DIR = Path(_cache_dir_env)
if not CACHE_DIR.is_absolute():
    CACHE_DIR = BASE_DIR / CACHE_DIR
CACHE_DIR.mkdir(parents=True, exist_ok=True)

COINS_DATA_TTL = int(os.getenv("COINS_DATA_TTL", "1800"))       # 30 minutes
UNLOCK_SUMMARY_TTL = int(os.getenv("UNLOCK_SUMMARY_TTL", "1800"))
FEAR_GREED_TTL = int(os.getenv("FEAR_GREED_TTL", "3600"))       # 1 hour
NEWS_TTL = int(os.getenv("NEWS_TTL", "600"))                   # 10 minutes

# // API KEY CONFIG
COINGECKO_DEMO_API_KEY = os.getenv("COINGECKO_DEMO_API_KEY", "").strip()
# // API KEY CONFIG
COINGECKO_PRO_API_KEY = os.getenv("COINGECKO_PRO_API_KEY", "").strip()
# // API KEY CONFIG
COINGECKO_NEWS_API = os.getenv("COINGECKO_NEWS_API", "https://pro-api.coingecko.com/api/v3/news").strip()  # needs CoinGecko API plan that supports /news
# // API KEY CONFIG
ENABLE_RSS_NEWS_FALLBACK = os.getenv("ENABLE_RSS_NEWS_FALLBACK", "true").strip().lower() in {"1", "true", "yes", "on"}

# // API KEY CONFIG
# CoinMarketCap key stays only on the backend. Never put this key in Flutter.
CMC_API_KEY = os.getenv("CMC_API_KEY", "").strip()
CMC_BASE_URL = os.getenv("CMC_BASE_URL", "https://pro-api.coinmarketcap.com").strip().rstrip("/")
# cmc_first = use CMC listings/quotes as the top-1000 market source, then use CoinGecko for charts.
# coingecko = old behavior.
MARKET_DATA_PROVIDER = os.getenv("MARKET_DATA_PROVIDER", "cmc_first").strip().lower()
if MARKET_DATA_PROVIDER not in {"cmc_first", "cmc", "coingecko"}:
    MARKET_DATA_PROVIDER = "cmc_first"
# Hard rule for this app: ranking/list/dashboard top coins are controlled by MARKET_DATA_PROVIDER.
# CoinGecko is chart-only unless MARKET_DATA_PROVIDER=coingecko.
CMC_TIMEOUT = int(os.getenv("CMC_TIMEOUT", str(EXTERNAL_API_TIMEOUT)))
CMC_BACKOFF_SECONDS = int(os.getenv("CMC_BACKOFF_SECONDS", "300"))
CMC_TOP_LIMIT = int(os.getenv("CMC_TOP_LIMIT", str(APP_TOKEN_LIMIT)))
CMC_TOP_LIMIT = max(1, min(CMC_TOP_LIMIT, APP_TOKEN_LIMIT))
CMC_AUX = os.getenv(
    "CMC_AUX",
    "num_market_pairs,cmc_rank,date_added,tags,platform,max_supply,circulating_supply,total_supply,"
    "market_cap_by_total_supply,volume_24h_reported,volume_7d,volume_7d_reported,"
    "volume_30d,volume_30d_reported,is_market_cap_included_in_calc"
).strip()
CMC_ID_MAP_CACHE: Dict[str, Any] = {"ts": 0.0, "data": {}}
CMC_RATE_LIMIT_BACKOFF_UNTIL = 0.0


def detect_manual_dir() -> Path:
    candidates = [
        os.getenv("MANUAL_TOKENS_DIR", ""),
        str(BASE_DIR / "manual_tokens"),
        str(BASE_DIR / "manual_tokens"),
        str(BASE_DIR.parent / "manual_tokens"),
        str(Path.cwd() / "manual_tokens"),
        "C:/token_manual_data/manual_tokens",
        "C:/token_manual_data/manual_tokens",
    ]
    for c in candidates:
        if c and Path(c).exists() and Path(c).is_dir():
            return Path(c)
    return BASE_DIR / "manual_tokens"


MANUAL_DIR = detect_manual_dir()
APP_DATA_DIR = BASE_DIR / "app_user_data"
APP_DATA_DIR.mkdir(exist_ok=True)

WATCHLIST_FILE = APP_DATA_DIR / "watchlist.json"
PORTFOLIO_FILE = APP_DATA_DIR / "portfolio.json"
TOP_CACHE_FILE = APP_DATA_DIR / "cmc_top1000_cache.json"
OLD_TOP_CACHE_FILE = APP_DATA_DIR / "coingecko_top1000_cache.json"


# ============================================================
# FASTAPI
# ============================================================

app = FastAPI(title="Token Unlock Tracker Backend", version=APP_VERSION)

# Gzip compress JSON responses when the client sends Accept-Encoding: gzip.
app.add_middleware(GZipMiddleware, minimum_size=500)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


# ============================================================
# STORES
# ============================================================

MANUAL: Dict[str, Dict[str, Any]] = {}
MANUAL_ALIAS: Dict[str, str] = {}

MASTER: Dict[str, Dict[str, Any]] = {}
MASTER_ALIAS: Dict[str, str] = {}

MECH: Dict[str, Dict[str, Any]] = {}
MECH_ALIAS: Dict[str, str] = {}

LOADED_FILES: List[Dict[str, Any]] = []
LOAD_ERRORS: List[Dict[str, Any]] = []

TOP_MARKETS_CACHE: Dict[str, Any] = {"ts": 0.0, "rows": []}
MARKET_CACHE: Dict[str, Dict[str, Any]] = {}
CHART_CACHE: Dict[str, Dict[str, Any]] = {}
NEWS_ARTICLE_CACHE: Dict[str, Dict[str, Any]] = {}
DETAIL_CACHE: Dict[str, Dict[str, Any]] = {}
DASHBOARD_CACHE: Dict[str, Any] = {"ts": 0.0, "data": None}
EVENTS_CACHE: Dict[str, Dict[str, Any]] = {}
UNLOCK_WINDOWS_CACHE: Dict[str, Any] = {"ts": 0.0, "date": "", "data": None}
APP_ROWS_CACHE: Dict[str, Any] = {"ts": 0.0, "limit": 0, "data": None}
SEARCH_CACHE: Dict[str, Dict[str, Any]] = {}
RATE_LIMIT_BACKOFF_UNTIL = 0.0
REFRESH_STATE: Dict[str, Any] = {"running": False, "last_refresh": None, "error": None, "auto_price_refresh": AUTO_PRICE_REFRESH, "next_auto_refresh_in_seconds": PRICE_TTL, "mode": "cache_first", "rate_limited_until": None}

# Fast derived indexes.
# TOP_MARKETS_INDEX removes repeated 1000-row scans for token lookup.
# LIGHT_ROW_INDEX keeps prebuilt list/search rows so /tokens and /search do not rebuild
# supply preview data on every request.
TOP_MARKETS_INDEX: Dict[str, Dict[str, Any]] = {}
LIGHT_ROW_INDEX: Dict[str, Dict[str, Any]] = {}
_PRICE_MAP_CACHE: Dict[str, Any] = {"ts": 0.0, "data": {}}
ENDPOINT_CACHE: Dict[str, Dict[str, Any]] = {}
ENDPOINT_CACHE_LOCK = threading.Lock()
CACHE_LOCK = threading.Lock()


def cache_get(cache: Dict[str, Any], cache_key: str, default: Any = None) -> Any:
    with CACHE_LOCK:
        return cache.get(cache_key, default)


def cache_set(cache: Dict[str, Any], cache_key: str, value: Any) -> None:
    with CACHE_LOCK:
        cache[cache_key] = value


def cache_update(cache: Dict[str, Any], value: Dict[str, Any]) -> None:
    with CACHE_LOCK:
        cache.update(value)


def cache_clear(cache: Dict[str, Any]) -> None:
    with CACHE_LOCK:
        cache.clear()


def cache_pop(cache: Dict[str, Any], cache_key: str, default: Any = None) -> Any:
    with CACHE_LOCK:
        return cache.pop(cache_key, default)


def cache_keys(cache: Dict[str, Any]) -> List[str]:
    with CACHE_LOCK:
        return list(cache.keys())


def cache_items(cache: Dict[str, Any]) -> List[Tuple[str, Any]]:
    with CACHE_LOCK:
        return list(cache.items())

UNLOCK_RECORD_INDEX_CACHE: Dict[str, Any] = {"signature": None, "data": None}


# ============================================================
# BASIC HELPERS
# ============================================================

def s(v: Any) -> str:
    return "" if v is None else str(v).strip()


def low(v: Any) -> str:
    return s(v).lower()


def key(v: Any) -> str:
    return (
        s(v)
        .lower()
        .replace("_", "-")
        .replace(" ", "-")
        .replace("/", "-")
        .replace(".", "-")
    )


def n(v: Any, default: float = 0.0) -> float:
    try:
        if v is None or v == "":
            return default
        if isinstance(v, bool):
            return default
        if isinstance(v, str):
            x = v.strip().replace(",", "").replace("$", "").replace("%", "")
            if not x or x.lower() in {"none", "null", "nan", "tbh", "-", "not available", "n/a"}:
                return default
            mult = 1.0
            xl = x.lower()
            if xl.endswith("t"):
                mult = 1e12
                x = x[:-1]
            elif xl.endswith("b"):
                mult = 1e9
                x = x[:-1]
            elif xl.endswith("m"):
                mult = 1e6
                x = x[:-1]
            elif xl.endswith("k"):
                mult = 1e3
                x = x[:-1]
            return float(x) * mult
        value = float(v)
        if not math.isfinite(value):
            return default
        return value
    except Exception:
        return default


def first_num(*vals: Any) -> float:
    for v in vals:
        x = n(v, math.nan)
        if not math.isnan(x) and x != 0:
            return x
    return 0.0


def first_num_allow_zero(*vals: Any) -> float:
    for v in vals:
        x = n(v, math.nan)
        if not math.isnan(x):
            return x
    return 0.0


def pct(part: float, total: float) -> float:
    return round((part / total) * 100, 6) if total else 0.0


def clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def uniq(items: List[str]) -> List[str]:
    out = []
    seen = set()
    for item in items:
        item = s(item)
        if item and item.lower() not in seen:
            out.append(item)
            seen.add(item.lower())
    return out


def usd(v: Any) -> str:
    x = n(v)
    sign = "-" if x < 0 else ""
    x = abs(x)
    if x >= 1e12:
        return f"{sign}${x / 1e12:.2f}T"
    if x >= 1e9:
        return f"{sign}${x / 1e9:.2f}B"
    if x >= 1e6:
        return f"{sign}${x / 1e6:.2f}M"
    if x >= 1e3:
        return f"{sign}${x / 1e3:.2f}K"
    if x >= 1:
        return f"{sign}${x:.2f}"
    if x > 0:
        return f"{sign}${x:.6f}"
    return "$0.00"


def price_fmt(v: Any) -> str:
    x = n(v)
    if x >= 1:
        return f"${x:.2f}"
    if x > 0:
        return f"${x:.8f}".rstrip("0").rstrip(".")
    return "$0.00"


def tok(v: Any, symbol: str = "") -> str:
    x = n(v)
    sign = "-" if x < 0 else ""
    x = abs(x)
    if x >= 1e12:
        text = f"{sign}{x / 1e12:.2f}T"
    elif x >= 1e9:
        text = f"{sign}{x / 1e9:.2f}B"
    elif x >= 1e6:
        text = f"{sign}{x / 1e6:.2f}M"
    elif x >= 1e3:
        text = f"{sign}{x / 1e3:.2f}K"
    else:
        text = f"{sign}{x:.2f}"
    sym = s(symbol).upper()
    return f"{text} {sym}".strip()


def parse_date(v: Any) -> Optional[date]:
    if not v:
        return None
    if isinstance(v, (int, float)):
        try:
            ts = float(v)
            if ts > 10_000_000_000:
                ts = ts / 1000
            return datetime.fromtimestamp(ts).date()
        except Exception:
            return None
    t = s(v).replace("Z", "")[:10]
    for fmt in ["%Y-%m-%d", "%b %d, %Y", "%B %d, %Y", "%m/%d/%Y", "%d/%m/%Y"]:
        try:
            return datetime.strptime(t, fmt).date()
        except Exception:
            pass
    try:
        return datetime.fromisoformat(t).date()
    except Exception:
        return None



def today_date() -> date:
    """Central date helper. Set APP_TODAY=2026-02-26 only if you want to test that date."""
    if APP_TODAY_OVERRIDE:
        d = parse_date(APP_TODAY_OVERRIDE)
        if d:
            return d
    return date.today()


def existing_usd_value(obj: Dict[str, Any]) -> Optional[float]:
    """Read USD value already saved in master/manual data. Returns None if truly missing."""
    keys = [
        "total_usd", "usd_value", "value_usd", "unlock_value_usd", "unlock_usd",
        "dollar_value", "unlock_day_dollar_value", "historical_usd", "historical_value_usd",
        "event_usd", "event_value_usd", "value_at_unlock_usd", "unlock_date_value_usd",
        "market_value_usd", "total_value_usd", "current_value_usd",
        "tge_total_usd", "tge_value_usd", "tge_unlock_usd", "usd_value_at_tge",
        "initial_unlock_usd", "market_cap_at_tge"
    ]
    for k in keys:
        if k in obj and obj.get(k) not in [None, "", "N/A", "n/a", "null"]:
            x = n(obj.get(k), math.nan)
            if not math.isnan(x) and x > 0:
                return x
    return None


def existing_price_value(obj: Dict[str, Any]) -> Optional[float]:
    """Read historical/event-date price from master/manual data. Returns None if missing."""
    keys = [
        "price_on_date", "price_at_unlock", "unlock_date_price", "unlock_price", "event_price",
        "historical_price", "historical_price_usd", "unlock_day_price", "unlock_day_price_usd",
        "price_usd", "token_price_usd", "price", "price_raw",
        "tge_price_used", "tge_price", "tge_price_usd", "price_at_tge", "launch_price",
        "initial_price", "public_sale_price", "ico_price", "sale_price",
        "live_price_used"
    ]
    for k in keys:
        if k in obj and obj.get(k) not in [None, "", "N/A", "n/a", "null"]:
            x = n(obj.get(k), math.nan)
            if not math.isnan(x) and x > 0:
                return x
    return None


def resolve_event_price_and_usd(ev: Dict[str, Any], total_tokens: float, live_price: float, is_past: bool) -> Dict[str, Any]:
    """
    Correct value rule:
    - Past events use saved historical event price/value only.
    - Today and future events use current live price.
    - If past historical price/value is missing, USD is unavailable, not today's price.
    """
    hist_price = existing_price_value(ev)
    hist_usd = existing_usd_value(ev)
    if hist_price is None and hist_usd is not None and total_tokens > 0:
        hist_price = hist_usd / total_tokens
    if hist_usd is None and hist_price is not None and total_tokens > 0:
        hist_usd = total_tokens * hist_price

    if is_past:
        if hist_price is not None or hist_usd is not None:
            price_used = hist_price or 0.0
            usd_value = hist_usd if hist_usd is not None else total_tokens * price_used
            return {
                "price_used": price_used,
                "price_used_fmt": price_fmt(price_used),
                "total_usd": usd_value,
                "total_usd_fmt": usd(usd_value),
                "usd_available": True,
                "price_type": "historical_event_date_price",
                "usd_formula": "past unlock tokens * historical event-date price from master/manual data",
                "usd_refresh_rule": "Past event USD is fixed from event-date historical price, not live price.",
            }
        return {
            "price_used": None,
            "price_used_fmt": "N/A",
            "total_usd": None,
            "total_usd_fmt": "N/A",
            "usd_available": False,
            "price_type": "historical_price_missing",
            "usd_formula": "historical price missing, so backend does not use today's price",
            "usd_refresh_rule": "Past event USD stays unavailable until historical price/value is added.",
        }

    usd_value = total_tokens * live_price if total_tokens > 0 and live_price > 0 else 0.0
    return {
        "price_used": live_price,
        "price_used_fmt": price_fmt(live_price),
        "total_usd": usd_value,
        "total_usd_fmt": usd(usd_value),
        "usd_available": True,
        "price_type": "live_price_today_or_future",
        "usd_formula": "today/future unlock tokens * current live token price",
        "usd_refresh_rule": "Today and future USD values update whenever backend refreshes live price.",
    }


def first_positive_from_keys(obj: Dict[str, Any], keys: List[str]) -> Optional[float]:
    """Return the first positive numeric value from a dict for the provided keys."""
    if not isinstance(obj, dict):
        return None
    for k in keys:
        if k in obj and obj.get(k) not in [None, "", "N/A", "n/a", "null", "Not available"]:
            x = n(obj.get(k), math.nan)
            if not math.isnan(x) and x > 0:
                return x
    return None


def tge_candidate_dicts(raw: Dict[str, Any], tge_raw: Dict[str, Any], tge_events: Optional[List[Dict[str, Any]]] = None) -> List[Dict[str, Any]]:
    """Collect only manual/master-backed locations where TGE price/value may be stored."""
    candidates: List[Dict[str, Any]] = []

    def add(obj: Any) -> None:
        if isinstance(obj, dict) and obj not in candidates:
            candidates.append(obj)

    add(tge_raw)
    add(raw)

    for parent_key in ["app_views", "raw_master_data", "market_data", "global_metrics", "supply_status"]:
        parent = raw.get(parent_key)
        if isinstance(parent, dict):
            add(parent)
            add(parent.get("tge"))

    for k in ["tge", "tge_data", "launch", "launch_data", "genesis", "initial_supply", "initial_circulating_supply"]:
        add(raw.get(k))
        if isinstance(raw.get("raw_master_data"), dict):
            add(raw["raw_master_data"].get(k))
        if isinstance(raw.get("app_views"), dict):
            add(raw["app_views"].get(k))

    for e in tge_events or []:
        add(e)
        for a in e.get("allocations", []) or []:
            add(a)

    return candidates


def resolve_tge_price_and_usd_from_data(
    raw: Dict[str, Any],
    tge_raw: Dict[str, Any],
    tge_events: List[Dict[str, Any]],
    total_tokens: float,
) -> Dict[str, Any]:
    """
    TGE value rule:
    - TGE price/value must come from manual/master backup data.
    - It never falls back to today's live price.
    - If a saved TGE USD value exists but price is missing, price is derived as USD / TGE tokens.
    """
    price_keys = [
        "tge_price", "tge_price_usd", "price_at_tge", "tge_token_price", "token_price_at_tge",
        "price_on_tge", "launch_price", "launch_price_usd", "genesis_price", "genesis_price_usd",
        "initial_price", "initial_token_price", "initial_sale_price", "public_sale_price",
        "ico_price", "ido_price", "sale_price", "token_sale_price",
        "historical_price", "event_price", "price_on_date", "unlock_day_price", "unlock_price",
    ]
    usd_keys = [
        "tge_usd", "tge_value_usd", "tge_total_usd", "tge_market_value_usd",
        "launch_value_usd", "launch_market_cap", "initial_market_cap",
        "initial_circulating_market_cap", "initial_circulating_supply_usd",
        "total_usd", "usd_value", "value_usd", "historical_usd", "unlock_day_dollar_value",
    ]

    price_val: Optional[float] = None
    usd_val: Optional[float] = None
    source_key = "manual_or_master_tge_data"

    for obj in tge_candidate_dicts(raw, tge_raw, tge_events):
        if price_val is None:
            price_val = first_positive_from_keys(obj, price_keys)
        if usd_val is None:
            usd_val = first_positive_from_keys(obj, usd_keys)
        if price_val is not None or usd_val is not None:
            source_key = s(obj.get("source") or obj.get("data_source") or obj.get("price_source") or source_key)
            break

    if price_val is None and usd_val is not None and total_tokens > 0:
        price_val = usd_val / total_tokens
    if usd_val is None and price_val is not None and total_tokens > 0:
        usd_val = total_tokens * price_val

    if price_val is not None or usd_val is not None:
        return {
            "price_used": price_val,
            "price_used_fmt": price_fmt(price_val),
            "total_usd": usd_val,
            "total_usd_fmt": usd(usd_val),
            "usd_available": True,
            "price_type": "tge_manual_or_master_backup_price",
            "price_source": source_key,
            "usd_formula": "TGE unlocked tokens * TGE price from manual/master backup data",
            "usd_refresh_rule": "TGE USD is fixed from manual/master TGE data and never recalculated from live price.",
        }

    return {
        "price_used": None,
        "price_used_fmt": "N/A",
        "total_usd": None,
        "total_usd_fmt": "N/A",
        "usd_available": False,
        "price_type": "tge_price_missing_in_manual_master",
        "price_source": "manual_or_master_missing",
        "usd_formula": "TGE price/value missing in manual/master data",
        "usd_refresh_rule": "TGE value remains N/A until tge_price, price_at_tge, tge_usd, or tge_value_usd is added to manual/master data.",
    }


def chart_days_for_range(range_name: str) -> str:
    return {"1d": "1", "7d": "7", "30d": "30", "90d": "90"}.get(range_name, "7")


def chart_interval_for_range(range_name: str) -> Optional[str]:
    """
    CoinGecko market_chart has useful auto granularity.
    Do not force hourly for 1D/7D/30D/90D; let CoinGecko return the best intraday/daily mix.
    Use daily only for longer ranges to keep payload stable and small.
    """
    return None


def normalize_chart_series(series: Any, require_positive_value: bool = False) -> List[List[float]]:
    out: List[List[float]] = []
    if not isinstance(series, list):
        return out
    for point in series:
        if not isinstance(point, (list, tuple)) or len(point) < 2:
            continue
        ts = n(point[0], math.nan)
        val = n(point[1], math.nan)
        if math.isnan(ts) or math.isnan(val):
            continue
        if require_positive_value and val <= 0:
            continue
        out.append([int(ts), float(val)])
    return out


def chart_stats_from_prices(prices: List[List[float]]) -> Dict[str, Any]:
    if not prices:
        return {
            "first_price": None,
            "last_price": None,
            "change_percent": None,
            "high": None,
            "low": None,
            "last_updated": datetime.utcnow().isoformat() + "Z",
        }

    values = [n(p[1]) for p in prices if isinstance(p, list) and len(p) >= 2 and n(p[1]) > 0]
    if not values:
        return {
            "first_price": None,
            "last_price": None,
            "change_percent": None,
            "high": None,
            "low": None,
            "last_updated": datetime.utcnow().isoformat() + "Z",
        }

    first_price = values[0]
    last_price = values[-1]
    last_ts = n(prices[-1][0], 0)
    last_updated = datetime.utcfromtimestamp(last_ts / 1000).isoformat() + "Z" if last_ts else datetime.utcnow().isoformat() + "Z"
    return {
        "first_price": first_price,
        "last_price": last_price,
        "change_percent": round(((last_price - first_price) / first_price) * 100, 6) if first_price else None,
        "high": max(values),
        "low": min(values),
        "last_updated": last_updated,
    }


def normalized_chart_payload(
    token: Dict[str, Any],
    range_name: str,
    interval: str,
    source: str,
    prices: Any,
    market_caps: Any = None,
    total_volumes: Any = None,
    message: str = "",
) -> Dict[str, Any]:
    clean_prices = normalize_chart_series(prices, require_positive_value=True)
    clean_market_caps = normalize_chart_series(market_caps or [], require_positive_value=False)
    clean_total_volumes = normalize_chart_series(total_volumes or [], require_positive_value=False)
    stats = chart_stats_from_prices(clean_prices)
    out = {
        "token": token,
        "range": range_name,
        "interval": interval,
        "source": source,
        "prices": clean_prices,
        "market_caps": clean_market_caps,
        "total_volumes": clean_total_volumes,
        "first_price": stats["first_price"],
        "last_price": stats["last_price"],
        "change_percent": stats["change_percent"],
        "high": stats["high"],
        "low": stats["low"],
        "last_updated": stats["last_updated"],
        "stage": "chart",
    }
    if message:
        out["message"] = message
    return out


def fallback_chart_from_detail(d: Dict[str, Any], range_name: str) -> Dict[str, Any]:
    token = d.get("token", {})
    mkt = d.get("live_market_data", {})
    spark = mkt.get("sparkline_7d") or []
    now_ms = int(time.time() * 1000)
    prices: List[List[float]] = []
    if isinstance(spark, list) and spark:
        vals = spark[-24:] if range_name == "1d" and len(spark) >= 24 else spark
        step_ms = 60 * 60 * 1000
        start = now_ms - step_ms * (len(vals) - 1)
        prices = [[start + i * step_ms, n(v)] for i, v in enumerate(vals) if n(v) > 0]

    return normalized_chart_payload(
        token=token,
        range_name=range_name,
        interval="fallback_hourly_sparkline",
        source="fallback_sparkline_7d" if prices else "chart_unavailable",
        prices=prices,
        market_caps=[],
        total_volumes=[],
        message="Fallback only. Main chart source is CoinGecko market_chart." if prices else "Chart data not available for this token.",
    )



def estimated_chart_from_market(token: Dict[str, Any], market_row: Optional[Dict[str, Any]], detail: Optional[Dict[str, Any]], range_name: str) -> Dict[str, Any]:
    """Last-resort non-empty chart fallback from live CMC/top-market data.

    Some CMC/manual ids do not have a matching CoinGecko market_chart id, and
    CoinGecko can also rate-limit or return an empty response. The Flutter chart
    must not go blank in those cases. This fallback builds a small deterministic
    price series from the latest live price plus CMC percentage-change fields.
    It is clearly marked as estimated and is only used when real chart data and
    sparkline data are unavailable.
    """
    mkt: Dict[str, Any] = {}
    if isinstance(detail, dict):
        for k in ["live_market_data", "market_data", "data"]:
            v = detail.get(k)
            if isinstance(v, dict):
                mkt.update(v)
    if isinstance(market_row, dict):
        mkt.update(market_row)

    price = first_num(
        mkt.get("price_raw"),
        mkt.get("current_price"),
        mkt.get("price_usd"),
        mkt.get("live_price"),
        mkt.get("price"),
    )
    if price <= 0:
        return {}

    if range_name == "1d":
        days_float = 1.0
        point_count = 24
        change_pct = first_num_allow_zero(mkt.get("change_24h"), mkt.get("percent_change_24h"), mkt.get("price_change_percentage_24h"))
    elif range_name == "7d":
        days_float = 7.0
        point_count = 42
        change_pct = first_num_allow_zero(mkt.get("change_7d"), mkt.get("percent_change_7d"), mkt.get("price_change_percentage_7d"))
    elif range_name == "30d":
        days_float = 30.0
        point_count = 60
        change_pct = first_num_allow_zero(mkt.get("change_30d"), mkt.get("percent_change_30d"), mkt.get("price_change_percentage_30d"))
    else:
        days_float = 90.0
        point_count = 90
        change_pct = first_num_allow_zero(
            mkt.get("change_90d"),
            mkt.get("percent_change_90d"),
            mkt.get("price_change_percentage_90d"),
            mkt.get("change_60d"),
            mkt.get("percent_change_60d"),
            mkt.get("change_30d"),
            mkt.get("percent_change_30d"),
        )

    # Reconstruct the approximate starting price from the quoted percentage change.
    if change_pct <= -95 or not math.isfinite(float(change_pct)):
        start_price = price
    else:
        start_price = price / (1.0 + (change_pct / 100.0)) if change_pct else price
    if start_price <= 0 or not math.isfinite(float(start_price)):
        start_price = price

    now_ms = int(time.time() * 1000)
    start_ms = now_ms - int(days_float * 24 * 60 * 60 * 1000)
    span_ms = max(1, now_ms - start_ms)
    prices: List[List[float]] = []
    for i in range(point_count):
        progress = i / max(1, point_count - 1)
        ts = start_ms + int(span_ms * progress)
        # Smooth curve with deterministic wave. When start==end (no change_pct data),
        # use a price-relative wave so the chart is never a flat straight line.
        base = start_price + ((price - start_price) * progress)
        if abs(price - start_price) < price * 0.0001:
            # No price change data — generate a visible wave from live price
            wave = math.sin(progress * math.pi * 2.0) * price * 0.015
        else:
            wave = math.sin(progress * math.pi * 2.0) * abs(price - start_price) * 0.04
        val = max(price * 0.000001, base + wave)
        prices.append([ts, float(val)])
    prices[-1] = [now_ms, float(price)]

    market_cap = first_num(mkt.get("market_cap_raw"), mkt.get("market_cap"))
    volume = first_num(mkt.get("volume_24h_raw"), mkt.get("total_volume"), mkt.get("volume_24h"))
    market_caps = [[pt[0], market_cap] for pt in prices] if market_cap > 0 else []
    total_volumes = [[pt[0], volume] for pt in prices] if volume > 0 else []

    return normalized_chart_payload(
        token=token,
        range_name=range_name,
        interval="estimated_from_live_quote",
        source="cmc_estimated_chart_fallback",
        prices=prices,
        market_caps=market_caps,
        total_volumes=total_volumes,
        message="Estimated fallback chart from live quote/change data because CoinGecko chart data was unavailable.",
    )

def read_json(path: Path, fallback: Any) -> Any:
    try:
        if path.exists():
            return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        pass
    return fallback


def write_json(path: Path, data: Any) -> None:
    path.parent.mkdir(exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def get_dict(obj: Dict[str, Any], name: str) -> Dict[str, Any]:
    return obj.get(name) if isinstance(obj.get(name), dict) else {}


# ============================================================
# META AND ALIASES
# ============================================================

def token_meta(obj: Dict[str, Any]) -> Dict[str, Any]:
    t = get_dict(obj, "token")
    md = get_dict(obj, "market_data")
    lm = get_dict(obj, "live_market_data")
    gm = get_dict(obj, "global_metrics")
    name = t.get("name") or obj.get("name") or obj.get("token_name") or obj.get("title") or lm.get("name") or ""
    symbol = t.get("symbol") or obj.get("symbol") or obj.get("token_symbol") or obj.get("ticker") or lm.get("symbol") or ""
    sid = t.get("id") or obj.get("id") or obj.get("slug") or key(name) or key(symbol)
    cg = (
        t.get("coingecko_id")
        or md.get("coingecko_id")
        or lm.get("coingecko_id")
        or obj.get("coingecko_id")
        or obj.get("coinGeckoId")
        or obj.get("coin_gecko_id")
        or sid
    )
    return {
        "id": sid,
        "slug": t.get("slug") or obj.get("slug") or sid,
        "symbol": s(symbol).upper(),
        "name": name,
        "coingecko_id": key(cg),
        "logo": t.get("logo") or obj.get("logo") or obj.get("image") or md.get("image") or lm.get("image") or "",
        "rank": t.get("rank") or obj.get("rank") or obj.get("market_cap_rank") or md.get("rank") or lm.get("rank"),
        "contract_address": t.get("contract_address") or obj.get("contract_address") or md.get("contract_address") or "",
    }


def aliases_from_meta(m: Dict[str, Any]) -> List[str]:
    arr = []
    for k in ["id", "slug", "symbol", "name", "coingecko_id", "contract_address"]:
        if m.get(k):
            arr += [low(m[k]), key(m[k])]
    return uniq(arr)


def register_alias(alias_map: Dict[str, str], aliases: List[str], token_key: str) -> None:
    for a in aliases:
        if a:
            alias_map[a] = token_key


def identity_set(m: Dict[str, Any]) -> set:
    return set(aliases_from_meta(m))


# ============================================================
# LOAD MANUAL / MASTER / MECHANISM FILES
# ============================================================

def looks_like_full_token(obj: Dict[str, Any]) -> bool:
    return any(
        k in obj
        for k in [
            "allocations",
            "unlock_by_allocation",
            "global_metrics",
            "supply_status",
            "past_events",
            "future_events",
            "today_events",
            "all_events",
            "next_unlock",
            "tge",
        ]
    )


def is_mechanism_file(name: str) -> bool:
    x = name.lower()
    return "supply_mechanism" in x or "mechanism" in x or "mechanics" in x


def json_objects(raw: Any) -> List[Dict[str, Any]]:
    if isinstance(raw, dict):
        if isinstance(raw.get("coins"), dict):
            out = []
            for k, v in raw["coins"].items():
                if isinstance(v, dict):
                    row = copy.deepcopy(v)
                    row.setdefault("id", k)
                    out.append(row)
            return out
        for name in ["tokens", "data", "items", "records", "results"]:
            if isinstance(raw.get(name), list):
                return [x for x in raw[name] if isinstance(x, dict)]
        return [raw]
    if isinstance(raw, list):
        return [x for x in raw if isinstance(x, dict)]
    return []


def add_manual(path: Path, raw: Any) -> int:
    count = 0
    for obj in json_objects(raw):
        if not looks_like_full_token(obj):
            continue
        m = token_meta(obj)
        k = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name"))
        if not k:
            continue
        MANUAL[k] = {"file": str(path), "data": obj, "meta": m, "source": "manual_corrected"}
        register_alias(MANUAL_ALIAS, aliases_from_meta(m), k)
        count += 1
    return count


def add_master(path: Path, raw: Any) -> int:
    count = 0
    for obj in json_objects(raw):
        m = token_meta(obj)
        k = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name"))
        if not k:
            continue
        MASTER[k] = {"file": str(path), "data": obj, "meta": m, "source": "master_backup"}
        register_alias(MASTER_ALIAS, aliases_from_meta(m), k)
        count += 1
    return count


def add_mechanism(path: Path, raw: Any) -> int:
    count = 0
    for obj in json_objects(raw):
        m = token_meta(obj)
        k = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name"))
        if not k:
            continue
        MECH[k] = {"file": str(path), "data": obj, "meta": m, "source": "supply_mechanism"}
        register_alias(MECH_ALIAS, aliases_from_meta(m), k)
        count += 1
    return count


def scan_files() -> List[Path]:
    """Find every data JSON the backend should load.

    This fixes server/FileZilla deployments where MASTER_BACKUP.json may be
    inside /manual_tokens, in the app root, or both.  We load all JSON files
    from manual_tokens first, then root master files, while ignoring app cache
    files from app_user_data.
    """
    bad_ext = {".py", ".dart", ".txt", ".md", ".csv", ".zip", ".png", ".jpg", ".jpeg", ".webp"}
    candidates: List[Path] = []

    def add_dir_jsons(folder: Path) -> None:
        if not folder.exists() or not folder.is_dir():
            return
        # rglob handles future subfolders but still keeps startup fast for ~40 files.
        for p in folder.rglob("*.json"):
            if not p.is_file():
                continue
            if "app_user_data" in {part.lower() for part in p.parts}:
                continue
            if p.suffix.lower() in bad_ext:
                continue
            candidates.append(p.resolve())

    add_dir_jsons(MANUAL_DIR)

    # Also support MASTER_BACKUP.json in the same folder as app.py.
    for p in BASE_DIR.glob("*.json"):
        lname = p.name.lower()
        if "master" in lname or "backup" in lname:
            candidates.append(p.resolve())

    # De-duplicate by absolute path.
    seen = set()
    files: List[Path] = []
    for path in candidates:
        k = str(path).lower()
        if k not in seen:
            seen.add(k)
            files.append(path)

    # Load small manual corrections before huge master backup so manual wins
    # when records_for_events de-duplicates the same token.
    def sort_key(path: Path) -> Tuple[int, str]:
        lname = path.name.lower()
        is_master = 1 if ("master_backup" in lname or "master" in lname or "backup" in lname) else 0
        return (is_master, lname)

    return sorted(files, key=sort_key)


def load_all_files() -> None:
    MANUAL.clear()
    MANUAL_ALIAS.clear()
    MASTER.clear()
    MASTER_ALIAS.clear()
    MECH.clear()
    MECH_ALIAS.clear()
    LOADED_FILES.clear()
    LOAD_ERRORS.clear()
    cache_clear(DETAIL_CACHE)
    cache_clear(EVENTS_CACHE)
    cache_clear(SEARCH_CACHE)
    ENDPOINT_CACHE.clear()
    UNLOCK_RECORD_INDEX_CACHE.update({"signature": None, "data": None})
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
    UNLOCK_WINDOWS_CACHE.update({"ts": 0.0, "date": "", "data": None})
    APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
    clear_fast_indexes(clear_market_index=False)
    for p in scan_files():
        try:
            raw = json.loads(p.read_text(encoding="utf-8"))
            lname = p.name.lower()
            if "master_backup" in lname or "master" in lname:
                c = add_master(p, raw)
                typ = "master_backup"
            elif is_mechanism_file(lname):
                c = add_mechanism(p, raw)
                typ = "supply_mechanism"
            else:
                c = add_manual(p, raw)
                typ = "manual_corrected"
                if c == 0:
                    c = add_mechanism(p, raw)
                    typ = "supply_mechanism"
            LOADED_FILES.append({"file": str(p), "type": typ, "tokens": c})
        except Exception as e:
            LOAD_ERRORS.append({"file": str(p), "error": str(e)})


# ============================================================
# MATCHING
# ============================================================

def find_in(alias_map: Dict[str, str], table: Dict[str, Dict[str, Any]], identifier: Any) -> Optional[Dict[str, Any]]:
    for a in [low(identifier), key(identifier)]:
        if a in alias_map:
            return table.get(alias_map[a])
    return None


def find_manual_master(identifier: Any) -> Tuple[Optional[Dict[str, Any]], str]:
    r = find_in(MANUAL_ALIAS, MANUAL, identifier)
    if r:
        return r, "manual_corrected"
    r = find_in(MASTER_ALIAS, MASTER, identifier)
    if r:
        return r, "master_backup"
    return None, "coingecko_only"


def manual_record_matches_market_row(rec: Dict[str, Any], market_row: Optional[Dict[str, Any]], requested_identifier: Any = "") -> bool:
    """Prevent symbol/name alias collisions when a CMC/top-market row is already known.

    Some unrelated tokens use confusing symbols such as BITCOIN. If /bitcoin
    resolves to the real BTC market row, a manual/master record whose symbol is
    BITCOIN but whose id is a different token must not replace BTC detail/chart.
    """
    if not market_row or not isinstance(rec, dict):
        return True

    raw = rec.get("data", {}) if isinstance(rec.get("data"), dict) else {}
    meta = rec.get("meta") if isinstance(rec.get("meta"), dict) else token_meta(raw)

    rec_ids = {key(x) for x in [meta.get("id"), meta.get("slug"), meta.get("coingecko_id"), meta.get("contract_address")]}
    rec_ids = {x for x in rec_ids if x}
    market_ids = {key(x) for x in [
        market_row.get("id"),
        market_row.get("coingecko_id"),
        market_row.get("cmc_slug"),
        market_row.get("cmc_id"),
        market_row.get("slug"),
        market_row.get("contract_address"),
    ]}
    market_ids = {x for x in market_ids if x}

    req = key(requested_identifier)
    if req and req in rec_ids:
        return True
    if rec_ids and market_ids and rec_ids.intersection(market_ids):
        return True

    rec_symbol = s(meta.get("symbol")).upper()
    market_symbol = s(market_row.get("symbol")).upper()
    rec_name = key(meta.get("name"))
    market_name = key(market_row.get("name"))

    # Exact same name + symbol is safe. Symbol-only is not safe because many
    # coins share symbols or use misleading symbols.
    if rec_symbol and market_symbol and rec_symbol == market_symbol and rec_name and rec_name == market_name:
        return True

    return False


def find_mechanism(identifier: Any, m: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    tries = [identifier]
    if m:
        tries += aliases_from_meta(m)
    for x in tries:
        r = find_in(MECH_ALIAS, MECH, x)
        if r:
            return r.get("data", {})
    return {}



# ============================================================
# COINMARKETCAP FIRST MARKET DATA
# ============================================================

def cmc_headers() -> Dict[str, str]:
    return {
        "Accept": "application/json",
        "X-CMC_PRO_API_KEY": CMC_API_KEY,
    }


def cmc_get(path: str, params: Dict[str, Any], timeout: int = CMC_TIMEOUT) -> Any:
    """Server-side CoinMarketCap request. API key never reaches Flutter."""
    global CMC_RATE_LIMIT_BACKOFF_UNTIL
    if not CMC_API_KEY:
        return None
    now = time.time()
    if CMC_RATE_LIMIT_BACKOFF_UNTIL and now < CMC_RATE_LIMIT_BACKOFF_UNTIL:
        REFRESH_STATE["cmc_error"] = "CoinMarketCap backoff active. Serving cached/fallback data."
        REFRESH_STATE["cmc_rate_limited_until"] = datetime.fromtimestamp(CMC_RATE_LIMIT_BACKOFF_UNTIL).isoformat()
        return None
    try:
        url = CMC_BASE_URL + path
        r = requests.get(url, params=params, headers=cmc_headers(), timeout=min(int(timeout or EXTERNAL_API_TIMEOUT), EXTERNAL_API_TIMEOUT))
        if r.status_code == 200:
            payload = r.json()
            # CMC sometimes wraps list responses in {data:[...], status:{...}}
            return payload
        print(f"CoinMarketCap error {r.status_code}: {r.text[:180]}")
        if r.status_code == 429:
            CMC_RATE_LIMIT_BACKOFF_UNTIL = time.time() + CMC_BACKOFF_SECONDS
            REFRESH_STATE["cmc_error"] = "CMC 429 rate limit. Serving cached/fallback data."
            REFRESH_STATE["cmc_rate_limited_until"] = datetime.fromtimestamp(CMC_RATE_LIMIT_BACKOFF_UNTIL).isoformat()
    except Exception as exc:
        print(f"CoinMarketCap request failed: {exc}")
        REFRESH_STATE["cmc_error"] = str(exc)
    return None


def cmc_quote_usd(row: Dict[str, Any]) -> Dict[str, Any]:
    """Handle both current CMC quote shapes: quote.USD dict and v3 quote list."""
    quote = row.get("quote")
    if isinstance(quote, dict):
        usd_quote = quote.get("USD") or quote.get("usd")
        if isinstance(usd_quote, dict):
            return usd_quote
        # Some responses may return a single quote object directly.
        if any(k in quote for k in ["price", "market_cap", "volume_24h"]):
            return quote
    if isinstance(quote, list):
        for q in quote:
            if isinstance(q, dict) and s(q.get("symbol")).upper() == "USD":
                return q
        for q in quote:
            if isinstance(q, dict) and any(k in q for k in ["price", "market_cap", "volume_24h"]):
                return q
    return {}


def cmc_slug_to_coingecko_id(cmc_id: Any, slug: Any, symbol: Any, name: Any) -> str:
    """Best-effort CMC -> CoinGecko ID mapping.

    Most major assets use the same slug on both services. A small override table
    fixes common mismatches. For remaining assets, the chart endpoint can still
    resolve via CoinGecko search fallback.
    """
    cmc_id_s = s(cmc_id)
    slug_k = key(slug)
    symbol_u = s(symbol).upper()
    overrides = {
        # CMC slug -> CoinGecko id
        "bnb": "binancecoin",
        "avalanche": "avalanche-2",
        "near-protocol": "near",
        "optimism": "optimism",
        "render": "render-token",
        "injective": "injective-protocol",
        "immutable": "immutable-x",
        "theta-network": "theta-token",
        "the-graph": "the-graph",
        "fetch-ai": "fetch-ai",
        "bittensor": "bittensor",
        "internet-computer": "internet-computer",
        "stacks": "blockstack",
        "kaspa": "kaspa",
        "lido-dao": "lido-dao",
        "first-digital-usd": "first-digital-usd",
        "mantle": "mantle",
        "okb": "okb",
        "leo-token": "leo-token",
        "crypto-com-coin": "crypto-com-chain",
        "polygon-ecosystem-token": "matic-network",
    }
    symbol_overrides = {
        "BNB": "binancecoin",
        "AVAX": "avalanche-2",
        "NEAR": "near",
        "RENDER": "render-token",
        "INJ": "injective-protocol",
        "IMX": "immutable-x",
        "THETA": "theta-token",
        "CRO": "crypto-com-chain",
        "POL": "matic-network",
    }
    id_overrides = {
        "1839": "binancecoin",
        "5805": "avalanche-2",
        "6535": "near",
    }
    return id_overrides.get(cmc_id_s) or overrides.get(slug_k) or symbol_overrides.get(symbol_u) or slug_k or key(name) or key(symbol)


def normalize_cmc_market_row(r: Dict[str, Any]) -> Dict[str, Any]:
    quote = cmc_quote_usd(r)
    price = n(quote.get("price"))
    market_cap = n(quote.get("market_cap"))
    fdv = n(quote.get("fully_diluted_market_cap") or quote.get("fdv"))
    volume = n(quote.get("volume_24h"))
    circ = n(r.get("circulating_supply"))
    total = n(r.get("total_supply"))
    max_raw = n(r.get("max_supply"))
    max_effective = first_num(max_raw, total, circ)
    cmc_id = r.get("id")
    cmc_slug = r.get("slug") or key(r.get("name"))
    symbol = s(r.get("symbol")).upper()
    cg_id = cmc_slug_to_coingecko_id(cmc_id, cmc_slug, symbol, r.get("name"))
    platform = r.get("platform") if isinstance(r.get("platform"), dict) else {}
    logo = s(r.get("logo") or r.get("image"))
    return {
        "source": "coinmarketcap",
        "id": cg_id,                         # keep existing app behavior: id usable for CoinGecko chart
        "coingecko_id": cg_id,
        "cmc_id": cmc_id,
        "cmc_slug": cmc_slug,
        "slug": cg_id,
        "name": r.get("name"),
        "symbol": symbol,
        "image": logo,
        "logo": logo,
        "rank": r.get("cmc_rank") or r.get("rank"),
        "price_raw": price,
        "price": price_fmt(price),
        "market_cap_raw": market_cap,
        "market_cap": usd(market_cap),
        "fdv_raw": fdv,
        "fdv": usd(fdv),
        "volume_24h_raw": volume,
        "volume_24h": usd(volume),
        "change_1h": n(quote.get("percent_change_1h")),
        "change_24h": n(quote.get("percent_change_24h")),
        "change_7d": n(quote.get("percent_change_7d")),
        "change_30d": n(quote.get("percent_change_30d")),
        "circulating_supply_raw": circ,
        "total_supply_raw": total,
        "max_supply_raw": max_effective,
        "max_supply_original_raw": max_raw,
        "max_supply_available": bool(max_raw),
        "unlocked_circulating_supply_raw": n(r.get("unlocked_circulating_supply")),
        "unlocked_market_cap_raw": n(r.get("unlocked_market_cap")),
        "platform": platform,
        "contract_address": platform.get("token_address") or r.get("token_address") or "",
        "date_added": r.get("date_added"),
        "num_market_pairs": r.get("num_market_pairs"),
        "sparkline_7d": [],
        "last_updated": r.get("last_updated") or quote.get("last_updated"),
        "last_updated_at": int(time.time()),
        "market_data_provider": "coinmarketcap",
    }


def fetch_cmc_top_markets(limit: int = APP_TOKEN_LIMIT, force: bool = False) -> List[Dict[str, Any]]:
    """Fetch top market-cap tokens from CoinMarketCap.

    Top 1000 can be fetched in one CMC call. CMC charges credits based on returned
    rows, so keep a cache and never call it from every Flutter page request.
    """
    if not CMC_API_KEY:
        return []
    limit = max(1, min(int(limit), CMC_TOP_LIMIT, APP_TOKEN_LIMIT))
    payload = cmc_get(
        "/v3/cryptocurrency/listings/latest",
        {
            "start": "1",
            "limit": str(limit),
            "convert": "USD",
            "sort": "market_cap",
            "sort_dir": "desc",
            "cryptocurrency_type": "all",
            "aux": CMC_AUX,
        },
        timeout=CMC_TIMEOUT,
    )
    if not isinstance(payload, dict):
        return []
    rows = payload.get("data")
    if not isinstance(rows, list):
        return []
    out = [normalize_cmc_market_row(x) for x in rows if isinstance(x, dict)]
    return out[:limit]

# ============================================================
# COINGECKO
# ============================================================

def cg_base_url() -> str:
    if COINGECKO_PRO_API_KEY:
        return "https://pro-api.coingecko.com/api/v3"
    return "https://api.coingecko.com/api/v3"


def cg_headers() -> Dict[str, str]:
    h = {"accept": "application/json"}
    if COINGECKO_PRO_API_KEY:
        h["x-cg-pro-api-key"] = COINGECKO_PRO_API_KEY
    elif COINGECKO_DEMO_API_KEY:
        h["x-cg-demo-api-key"] = COINGECKO_DEMO_API_KEY
    return h


def cg_get(path: str, params: Dict[str, Any], timeout: int = COINGECKO_TIMEOUT) -> Any:
    try:
        timeout = min(int(timeout or EXTERNAL_API_TIMEOUT), EXTERNAL_API_TIMEOUT)
        r = requests.get(cg_base_url() + path, params=params, headers=cg_headers(), timeout=timeout)
        if r.status_code == 200:
            return r.json()
        print(f"CoinGecko error {r.status_code}: {r.text[:160]}")
        if r.status_code == 429:
            global RATE_LIMIT_BACKOFF_UNTIL
            RATE_LIMIT_BACKOFF_UNTIL = time.time() + int(os.getenv("COINGECKO_429_BACKOFF", "600"))
            REFRESH_STATE["error"] = "CoinGecko 429 rate limit. Serving cached prices and delaying network refresh."
            REFRESH_STATE["rate_limited_until"] = datetime.fromtimestamp(RATE_LIMIT_BACKOFF_UNTIL).isoformat()
    except Exception as exc:
        print(f"CoinGecko request failed: {exc}")
    return None


def normalize_market_row(r: Dict[str, Any]) -> Dict[str, Any]:
    price = n(r.get("current_price"))
    market_cap = n(r.get("market_cap"))
    fdv = n(r.get("fully_diluted_valuation"))
    volume = n(r.get("total_volume"))
    circ = n(r.get("circulating_supply"))
    total = n(r.get("total_supply"))
    max_raw = n(r.get("max_supply"))
    max_effective = first_num(max_raw, total, circ)
    sparkline = []
    if isinstance(r.get("sparkline_in_7d"), dict):
        raw = r.get("sparkline_in_7d", {}).get("price")
        if isinstance(raw, list):
            sparkline = [n(x) for x in raw if n(x) > 0]
    return {
        "source": "coingecko",
        "id": r.get("id"),
        "coingecko_id": r.get("id"),
        "name": r.get("name"),
        "symbol": s(r.get("symbol")).upper(),
        "image": r.get("image"),
        "logo": r.get("image"),
        "rank": r.get("market_cap_rank"),
        "price_raw": price,
        "price": price_fmt(price),
        "market_cap_raw": market_cap,
        "market_cap": usd(market_cap),
        "fdv_raw": fdv,
        "fdv": usd(fdv),
        "volume_24h_raw": volume,
        "volume_24h": usd(volume),
        "change_24h": n(r.get("price_change_percentage_24h")),
        "change_7d": n(r.get("price_change_percentage_7d_in_currency")),
        "change_30d": n(r.get("price_change_percentage_30d_in_currency")),
        "circulating_supply_raw": circ,
        "total_supply_raw": total,
        "max_supply_raw": max_effective,
        "max_supply_original_raw": max_raw,
        "max_supply_available": bool(max_raw),
        "sparkline_7d": sparkline,
        "last_updated": r.get("last_updated"),
        "last_updated_at": int(time.time()),
    }


def fetch_market_page(page: int, sparkline: bool = False) -> List[Dict[str, Any]]:
    data = cg_get(
        "/coins/markets",
        {
            "vs_currency": "usd",
            "order": "market_cap_desc",
            "per_page": 250,
            "page": page,
            "sparkline": "true" if sparkline else "false",
            "price_change_percentage": "24h,7d,30d",
        },
        timeout=COINGECKO_TIMEOUT,
    )
    if not isinstance(data, list):
        return []
    return [normalize_market_row(x) for x in data if isinstance(x, dict)]


def is_cmc_market_row(row: Dict[str, Any]) -> bool:
    """True only for CoinMarketCap market/listing rows.

    The app list/ranking must stay CMC-only. CoinGecko is allowed for
    charts, but must never be used as the top-1000 ranking source.
    """
    if not isinstance(row, dict):
        return False
    provider = low(row.get("market_data_provider") or row.get("source"))
    return provider in {"cmc", "coinmarketcap"} or bool(row.get("cmc_id"))


def rows_are_cmc_market_rows(rows: Any) -> bool:
    if not isinstance(rows, list) or not rows:
        return False
    cmc_count = sum(1 for row in rows if isinstance(row, dict) and is_cmc_market_row(row))
    return cmc_count >= max(1, int(len(rows) * 0.8))


def save_top_cache(rows: List[Dict[str, Any]]) -> None:
    if not rows:
        return
    try:
        provider = "cmc" if rows_are_cmc_market_rows(rows) else "coingecko"
        # In CMC mode we never save CoinGecko rows as the app ranking cache.
        if MARKET_DATA_PROVIDER in {"cmc_first", "cmc"} and provider != "cmc":
            print("Ignored CoinGecko top cache save because app ranking is CMC-only.")
            return
        write_json(
            TOP_CACHE_FILE,
            {
                "version": APP_VERSION,
                "provider": provider,
                "saved_at": datetime.utcnow().isoformat(),
                "ts": time.time(),
                "rows": rows,
            },
        )
    except Exception as exc:
        print(f"Could not save top cache: {exc}")


def rebuild_market_index() -> None:
    """Build O(1) lookup index for top-market rows.

    Duplicate symbols exist in crypto. Example: a low-rank token can use the
    symbol/name alias "BITCOIN" and must not overwrite real BTC for /bitcoin
    chart/detail lookup. For duplicate aliases, keep the better market-rank row.
    """
    idx: Dict[str, Dict[str, Any]] = {}

    def rank_value(row: Dict[str, Any]) -> int:
        r = n(row.get("rank"), 999999999)
        return int(r) if r > 0 else 999999999

    def put(alias: Any, row: Dict[str, Any]) -> None:
        k = key(alias)
        if not k:
            return
        existing = idx.get(k)
        if existing is None or rank_value(row) < rank_value(existing):
            idx[k] = row
        l = low(alias)
        if l:
            existing_l = idx.get(l)
            if existing_l is None or rank_value(row) < rank_value(existing_l):
                idx[l] = row

    for row in cache_get(TOP_MARKETS_CACHE, "rows") or []:
        if not isinstance(row, dict):
            continue
        for x in [
            row.get("id"),
            row.get("coingecko_id"),
            row.get("cmc_id"),
            row.get("cmc_slug"),
            row.get("slug"),
            row.get("contract_address"),
            row.get("symbol"),
            row.get("name"),
            row.get("rank"),
        ]:
            put(x, row)
    TOP_MARKETS_INDEX.clear()
    TOP_MARKETS_INDEX.update(idx)


def clear_fast_indexes(clear_market_index: bool = False) -> None:
    """Clear derived caches after file/price refresh."""
    if clear_market_index:
        TOP_MARKETS_INDEX.clear()
    LIGHT_ROW_INDEX.clear()
    _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
    APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})


def prebuild_light_rows(limit: int = APP_TOKEN_LIMIT) -> None:
    """Prebuild lightweight app/search rows from cached top-market rows."""
    rows = cache_get(TOP_MARKETS_CACHE, "rows") or []
    if not rows:
        LIGHT_ROW_INDEX.clear()
        return

    idx: Dict[str, Dict[str, Any]] = {}
    for mkt in rows[: max(1, min(int(limit), APP_TOKEN_LIMIT))]:
        if not isinstance(mkt, dict):
            continue
        try:
            row = light_row_from_market(mkt)
        except Exception:
            continue
        rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
        if rid and rid not in idx:
            idx[rid] = row

    LIGHT_ROW_INDEX.clear()
    LIGHT_ROW_INDEX.update(idx)
    APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})


def load_top_cache() -> None:
    """Load only a CMC top-cache when app ranking is CMC-only.

    Older builds wrote CoinGecko rows to coingecko_top1000_cache.json. Loading
    that file made the app show CoinGecko rank/order after restart. This loader
    now ignores any non-CMC cache unless MARKET_DATA_PROVIDER=coingecko.
    """
    cache_paths = [TOP_CACHE_FILE]
    if OLD_TOP_CACHE_FILE not in cache_paths:
        cache_paths.append(OLD_TOP_CACHE_FILE)

    for path in cache_paths:
        try:
            payload = read_json(path, {})
            rows = payload.get("rows") if isinstance(payload, dict) else []
            if not isinstance(rows, list) or not rows:
                continue

            provider = low(payload.get("provider"))
            rows_are_cmc = rows_are_cmc_market_rows(rows)

            if MARKET_DATA_PROVIDER in {"cmc_first", "cmc"} and not rows_are_cmc:
                print(f"Ignored non-CMC disk cache: {path.name} ({len(rows)} tokens). App ranking is CMC-only.")
                continue

            cache_update(TOP_MARKETS_CACHE, {"ts": n(payload.get("ts"), time.time()), "rows": rows})
            rebuild_market_index()
            source_label = "CMC" if rows_are_cmc else (provider or "CoinGecko")
            print(f"Loaded {source_label} disk cache: {len(rows)} tokens from {path.name}")
            return
        except Exception as exc:
            print(f"Could not load top cache {path}: {exc}")

    if MARKET_DATA_PROVIDER in {"cmc_first", "cmc"}:
        print("No valid CMC disk cache loaded. App will wait for CMC top-1000 refresh; CoinGecko ranking cache is disabled.")


def cmc_headers() -> Dict[str, str]:
    return {
        "Accepts": "application/json",
        "X-CMC_PRO_API_KEY": CMC_API_KEY,
    }


def cmc_get(path: str, params: Dict[str, Any], timeout: int = EXTERNAL_API_TIMEOUT) -> Any:
    if not CMC_API_KEY:
        print("CoinMarketCap error: CMC_API_KEY is missing")
        return None

    try:
        url = "https://pro-api.coinmarketcap.com/v1" + path
        r = requests.get(url, params=params, headers=cmc_headers(), timeout=timeout)

        if r.status_code == 200:
            return r.json()

        print(f"CoinMarketCap error {r.status_code}: {r.text[:300]}")
        return None

    except Exception as exc:
        print(f"CoinMarketCap request failed: {exc}")
        return None


def normalize_cmc_market_row(row: Dict[str, Any]) -> Dict[str, Any]:
    q = ((row.get("quote") or {}).get("USD") or {})
    cmc_id = row.get("id")
    slug = key(row.get("slug") or row.get("name") or row.get("symbol"))

    price = n(q.get("price"))
    market_cap = n(q.get("market_cap"))
    fdv = n(q.get("fully_diluted_market_cap"))
    volume = n(q.get("volume_24h"))

    circ = n(row.get("circulating_supply"))
    total = n(row.get("total_supply"))
    max_supply_original = n(row.get("max_supply"))
    max_supply = first_num(max_supply_original, total, circ)

    logo = f"https://s2.coinmarketcap.com/static/img/coins/64x64/{cmc_id}.png" if cmc_id else ""

    return {
        "source": "cmc",
        "market_data_provider": "cmc",

        "id": slug,
        "identifier": slug,
        "slug": slug,
        "coingecko_id": slug,   # chart mapping can be improved later
        "cmc_id": cmc_id,
        "cmc_slug": row.get("slug"),

        "name": row.get("name"),
        "symbol": s(row.get("symbol")).upper(),
        "image": logo,
        "logo": logo,

        "rank": row.get("cmc_rank"),

        "price_raw": price,
        "price": price_fmt(price),

        "market_cap_raw": market_cap,
        "market_cap": usd(market_cap),

        "fdv_raw": fdv,
        "fdv": usd(fdv),

        "volume_24h_raw": volume,
        "volume_24h": usd(volume),

        "change_1h": n(q.get("percent_change_1h")),
        "change_24h": n(q.get("percent_change_24h")),
        "change_7d": n(q.get("percent_change_7d")),
        "change_30d": n(q.get("percent_change_30d")),

        "circulating_supply_raw": circ,
        "total_supply_raw": total,
        "max_supply_raw": max_supply,
        "max_supply_original_raw": max_supply_original,
        "max_supply_available": bool(max_supply_original),

        "sparkline_7d": [],
        "last_updated": q.get("last_updated") or row.get("last_updated"),
        "last_updated_at": int(time.time()),
    }


def fetch_cmc_top_markets(limit: int = APP_TOKEN_LIMIT) -> List[Dict[str, Any]]:
    limit = max(1, min(int(limit), APP_TOKEN_LIMIT))
    rows: List[Dict[str, Any]] = []

    # Fetch in 200-coin chunks to keep CMC credit behavior predictable.
    for start in range(1, limit + 1, 200):
        page_limit = min(200, limit - len(rows))
        if page_limit <= 0:
            break

        payload = cmc_get(
            "/cryptocurrency/listings/latest",
            {
                "start": start,
                "limit": page_limit,
                "convert": "USD",
                "sort": "market_cap",
                "sort_dir": "desc",
                "cryptocurrency_type": "all",
            },
        )

        data = payload.get("data") if isinstance(payload, dict) else None
        if not isinstance(data, list) or not data:
            break

        rows.extend([normalize_cmc_market_row(x) for x in data if isinstance(x, dict)])

    return rows[:limit]


def _cmc_sorted_ids_hash(ids: List[str]) -> Tuple[str, List[str]]:
    clean = [s(x) for x in ids if s(x)]
    clean = uniq(clean)[:100]
    clean_sorted = sorted(clean, key=lambda x: str(x))
    digest = hashlib.sha1(",".join(clean_sorted).encode("utf-8", errors="ignore")).hexdigest()[:16]
    return digest, clean_sorted


def _index_cmc_quote_rows(rows: List[Dict[str, Any]]) -> Dict[str, Dict[str, Any]]:
    out: Dict[str, Dict[str, Any]] = {}
    for row in rows:
        if not isinstance(row, dict):
            continue
        for x in [row.get("cmc_id"), row.get("id"), row.get("slug"), row.get("cmc_slug"), row.get("symbol"), row.get("name"), row.get("coingecko_id")]:
            k = key(x)
            if k:
                out[k] = row
            raw = s(x)
            if raw:
                out[raw] = row
    return out


def _refresh_cmc_quotes_cache(ids: List[str], cache_key: Optional[str] = None) -> Dict[str, Dict[str, Any]]:
    digest, clean_ids = _cmc_sorted_ids_hash(ids)
    if not clean_ids:
        return {}
    cache_key = cache_key or f"cmc_quotes_{digest}"
    payload = cmc_get(
        "/cryptocurrency/quotes/latest",
        {"id": ",".join(clean_ids), "convert": "USD"},
        timeout=min(CMC_TIMEOUT, EXTERNAL_API_TIMEOUT),
    )
    data = payload.get("data") if isinstance(payload, dict) else None
    if not isinstance(data, dict) or not data:
        return {}
    rows = [normalize_cmc_market_row(x) for x in data.values() if isinstance(x, dict)]
    indexed = _index_cmc_quote_rows(rows)
    if indexed:
        cache_set(MARKET_CACHE, cache_key, {"ts": time.time(), "data": indexed})
    return indexed


def get_fresh_cmc_quotes(ids: List[str]) -> Dict[str, Dict[str, Any]]:
    """Fetch latest CMC quotes for up to 100 IDs with cache-first stale serving."""
    digest, clean_ids = _cmc_sorted_ids_hash(ids)
    if not clean_ids:
        return {}
    cache_key = f"cmc_quotes_{digest}"
    now = time.time()
    cached = cache_get(MARKET_CACHE, cache_key)
    if isinstance(cached, dict) and isinstance(cached.get("data"), dict):
        age = now - n(cached.get("ts"), 0.0)
        if age < PRICE_TTL:
            return cached["data"]
        # Serve stale immediately and refresh in the background so dashboard does not block.
        print(f"[{_cache_timestamp()}] CMC quotes cache stale; serving stale and refreshing in background")
        threading.Thread(target=_refresh_cmc_quotes_cache, args=(clean_ids, cache_key), daemon=True).start()
        return cached["data"]
    return _refresh_cmc_quotes_cache(clean_ids, cache_key)


def apply_cmc_quotes_to_coin_rows(rows: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    cmc_ids = [s(r.get("cmc_id")) for r in rows if isinstance(r, dict) and s(r.get("cmc_id"))]
    quotes = get_fresh_cmc_quotes(cmc_ids) if cmc_ids else {}
    if not quotes:
        return rows
    for row in rows:
        if not isinstance(row, dict):
            continue
        qrow = quotes.get(s(row.get("cmc_id"))) or quotes.get(key(row.get("cmc_id"))) or quotes.get(key(row.get("symbol"))) or quotes.get(key(row.get("name")))
        if not qrow:
            continue
        price = n(qrow.get("price_raw"), math.nan)
        market_cap = n(qrow.get("market_cap_raw"), math.nan)
        volume = n(qrow.get("volume_24h_raw"), math.nan)
        change = n(qrow.get("change_24h"), math.nan)
        if not math.isnan(price) and price > 0:
            row["price_raw"] = price
            row["price"] = price_fmt(price)
        if not math.isnan(market_cap) and market_cap > 0:
            row["market_cap_raw"] = market_cap
            row["market_cap"] = usd(market_cap)
        if not math.isnan(volume) and volume > 0:
            row["volume_24h_raw"] = volume
            row["volume_24h"] = usd(volume)
        if not math.isnan(change):
            row["change_24h"] = change
            row["price_change_percentage_24h"] = change
        row["market_data_provider"] = "cmc_quotes"
    return rows


def _cmc_info_rows(payload: Any) -> List[Dict[str, Any]]:
    data = payload.get("data") if isinstance(payload, dict) else None
    if isinstance(data, dict):
        return [x for x in data.values() if isinstance(x, dict)]
    if isinstance(data, list):
        return [x for x in data if isinstance(x, dict)]
    return []


def live_cmc_token_lookup(identifier: str, force: bool = False) -> Optional[Dict[str, Any]]:
    """Resolve one token from CMC info/quotes when local aliases/top cache are not ready."""
    ident = key(identifier)
    if not ident:
        return None
    cache_key = f"cmc_info_{ident}"
    now = time.time()
    cached = cache_get(DETAIL_CACHE, cache_key)
    if not force and isinstance(cached, dict) and now - n(cached.get("ts"), 0.0) < PRICE_TTL:
        data = cached.get("data")
        if isinstance(data, dict):
            return data

    info_rows: List[Dict[str, Any]] = []
    for param_name, param_value in [("slug", ident), ("symbol", s(identifier).upper())]:
        if not param_value:
            continue
        payload = cmc_get("/cryptocurrency/info", {param_name: param_value}, timeout=min(CMC_TIMEOUT, EXTERNAL_API_TIMEOUT))
        info_rows = _cmc_info_rows(payload)
        if info_rows:
            break

    if not info_rows:
        return None

    info = info_rows[0]
    cmc_id = info.get("id")
    symbol = s(info.get("symbol") or identifier).upper()
    slug = key(info.get("slug") or info.get("name") or symbol or identifier)
    quote_rows = get_fresh_cmc_quotes([s(cmc_id)]) if cmc_id else {}
    mkt = quote_rows.get(s(cmc_id)) or quote_rows.get(key(cmc_id)) or {}
    if not mkt:
        mkt = normalize_cmc_market_row({
            "id": cmc_id,
            "name": info.get("name") or s(identifier),
            "symbol": symbol,
            "slug": slug,
            "quote": {"USD": {}},
        })
    mkt.update({
        "id": mkt.get("id") or slug,
        "identifier": mkt.get("identifier") or slug,
        "slug": mkt.get("slug") or slug,
        "coingecko_id": mkt.get("coingecko_id") or slug,
        "cmc_id": cmc_id or mkt.get("cmc_id"),
        "cmc_slug": info.get("slug") or mkt.get("cmc_slug"),
        "name": info.get("name") or mkt.get("name") or s(identifier),
        "symbol": symbol or mkt.get("symbol"),
        "image": info.get("logo") or mkt.get("image") or mkt.get("logo"),
        "logo": info.get("logo") or mkt.get("logo") or mkt.get("image"),
        "market_data_provider": "cmc_info_quotes",
        "source": "cmc",
    })

    cache_set(DETAIL_CACHE, cache_key, {"ts": now, "data": copy.deepcopy(mkt)})
    for alias in [ident, s(identifier).upper(), s(cmc_id), slug, key(info.get("name")), key(symbol)]:
        if alias:
            cache_set(MARKET_CACHE, alias, {"ts": now, "data": mkt})
    return mkt


def fetch_top_markets(limit: int = APP_TOKEN_LIMIT, sparkline: bool = False, force: bool = False) -> List[Dict[str, Any]]:
    """
    CMC-first top market loader.

    CoinMarketCap is used for:
    - top 1000 coins
    - rank
    - price
    - market cap
    - 24h volume
    - 1h / 24h / 7d / 30d change
    - supply fields

    CoinGecko remains only as fallback and for charts.
    """
    limit = max(1, min(int(limit), APP_TOKEN_LIMIT))
    now = time.time()
    cached_rows = cache_get(TOP_MARKETS_CACHE, "rows") or []

    if not TOP_MARKETS_INDEX and cached_rows:
        rebuild_market_index()

    cached_provider = ""
    if cached_rows and isinstance(cached_rows[0], dict):
        cached_provider = low(cached_rows[0].get("market_data_provider") or cached_rows[0].get("source"))

    # Only reuse cache if it is already CMC cache.
    if (
        not force
        and cached_rows
        and cached_provider in {"cmc", "coinmarketcap"}
        and len(cached_rows) >= limit
        and now - cache_get(TOP_MARKETS_CACHE, "ts", 0.0) < TOP_TTL
    ):
        return cached_rows[:limit]

    # Main source: CoinMarketCap
    if MARKET_DATA_PROVIDER in {"cmc_first", "cmc"} and CMC_API_KEY:
        rows = fetch_cmc_top_markets(limit)
        if rows:
            cache_update(TOP_MARKETS_CACHE, {"ts": now, "rows": rows[:limit]})
            rebuild_market_index()
            _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
            APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
            save_top_cache(rows[:limit])
            print(f"Loaded CoinMarketCap top cache: {len(rows[:limit])} tokens")
            return cache_get(TOP_MARKETS_CACHE, "rows", [])[:limit]

    # CMC-only mode: CoinGecko must never populate the app top-1000 ranking.
    # CoinGecko is still used later for charts only. If CMC fails, serve stale
    # CMC rows if we have them; otherwise return empty while the app shows loading.
    if MARKET_DATA_PROVIDER in {"cmc_first", "cmc"}:
        if cached_rows and cached_provider in {"cmc", "coinmarketcap"}:
            print("CMC refresh failed; serving stale CMC top cache. CoinGecko ranking fallback is disabled.")
            return cached_rows[:limit]
        print("CMC refresh failed and no CMC cache exists. CoinGecko ranking fallback is disabled.")
        return []

    # CoinGecko fallback is allowed only when explicitly configured.
    pages = math.ceil(limit / 250)
    rows: List[Dict[str, Any]] = []

    with ThreadPoolExecutor(max_workers=4) as executor:
        futures = {executor.submit(fetch_market_page, page, sparkline): page for page in range(1, pages + 1)}
        page_rows: Dict[int, List[Dict[str, Any]]] = {}

        for future in as_completed(futures):
            page = futures[future]
            try:
                page_rows[page] = future.result(timeout=COINGECKO_TIMEOUT + 3)
            except Exception:
                page_rows[page] = []

    for page in sorted(page_rows):
        rows.extend(page_rows[page])

    if rows:
        cache_update(TOP_MARKETS_CACHE, {"ts": now, "rows": rows[:limit]})
        rebuild_market_index()
        _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
        APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
        save_top_cache(rows[:limit])
        print(f"Loaded CoinGecko top cache: {len(rows[:limit])} tokens")
        return cache_get(TOP_MARKETS_CACHE, "rows", [])[:limit]

    if cached_rows:
        return cached_rows[:limit]

    return []

def refresh_top_markets_background(force: bool = False) -> None:
    """Cache-first CoinGecko refresh.

    Important speed rule:
    - Never clear working caches before a successful CoinGecko response.
    - Never force-fetch top 1000 every 3 minutes on the free API.
    - If cache is fresh or CoinGecko is rate-limited, return immediately and keep serving cached data.
    """
    global RATE_LIMIT_BACKOFF_UNTIL
    if REFRESH_STATE["running"]:
        return

    now = time.time()
    current_rows = cache_get(TOP_MARKETS_CACHE, "rows") or []
    cache_age = now - float(cache_get(TOP_MARKETS_CACHE, "ts") or 0.0)

    if RATE_LIMIT_BACKOFF_UNTIL and now < RATE_LIMIT_BACKOFF_UNTIL:
        REFRESH_STATE.update({
            "running": False,
            "error": "CoinGecko rate-limit backoff active. Serving cached data.",
            "top_market_count": len(current_rows),
            "cache_age_seconds": round(cache_age, 2),
            "rate_limited_until": datetime.fromtimestamp(RATE_LIMIT_BACKOFF_UNTIL).isoformat(),
        })
        return

    if not force and current_rows and len(current_rows) >= min(APP_TOKEN_LIMIT, 250) and cache_age < TOP_TTL:
        REFRESH_STATE.update({
            "running": False,
            "error": None,
            "last_refresh": REFRESH_STATE.get("last_refresh"),
            "top_market_count": len(current_rows),
            "cache_age_seconds": round(cache_age, 2),
            "message": "Skipped network refresh because cache is still fresh.",
        })
        return

    REFRESH_STATE.update({"running": True, "error": None, "mode": "cache_first_refresh"})
    try:
        rows = fetch_top_markets(APP_TOKEN_LIMIT, sparkline=False, force=force)
        if rows:
            rebuild_market_index()
            prebuild_light_rows(APP_TOKEN_LIMIT)
            # Only clear live-value caches AFTER a successful refresh.
            cache_clear(MARKET_CACHE)
            cache_clear(DETAIL_CACHE)
            DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
            UNLOCK_WINDOWS_CACHE.update({"ts": 0.0, "date": "", "data": None})
            cache_clear(EVENTS_CACHE)
            cache_clear(SEARCH_CACHE)
            _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
            APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
            prebuild_light_rows(APP_TOKEN_LIMIT)

        REFRESH_STATE["last_refresh"] = datetime.utcnow().isoformat()
        REFRESH_STATE["top_market_count"] = len(cache_get(TOP_MARKETS_CACHE, "rows") or [])
        REFRESH_STATE["cache_age_seconds"] = 0
        REFRESH_STATE["next_auto_refresh_in_seconds"] = TOP_TTL
    except Exception as exc:
        REFRESH_STATE["error"] = str(exc)
    finally:
        REFRESH_STATE["running"] = False


def auto_price_refresh_loop() -> None:
    """Optional backend-side auto refresh every PRICE_TTL seconds.

    Flutter can still call /refresh/prices every 3 minutes, but this makes the
    backend update prices even if the app is left open without pressing refresh.
    """
    while AUTO_PRICE_REFRESH:
        try:
            for remaining in range(max(PRICE_TTL, 30), 0, -5):
                REFRESH_STATE["next_auto_refresh_in_seconds"] = remaining
                time.sleep(5)
            refresh_top_markets_background()
        except Exception as exc:
            REFRESH_STATE["error"] = f"auto_price_refresh_loop: {exc}"
            time.sleep(30)


def top_market_by_identifier(identifier: Any, allow_network: bool = False) -> Optional[Dict[str, Any]]:
    """O(1) cache-first token lookup by id, symbol, name, rank, or CoinGecko id."""
    ident_key = key(identifier)
    ident_low = low(identifier)
    if not ident_key and not ident_low:
        return None

    if not TOP_MARKETS_INDEX and cache_get(TOP_MARKETS_CACHE, "rows"):
        rebuild_market_index()

    row = TOP_MARKETS_INDEX.get(ident_key) or TOP_MARKETS_INDEX.get(ident_low)
    if row:
        return row

    if allow_network:
        fetch_top_markets(APP_TOKEN_LIMIT, sparkline=False, force=False)
        row = TOP_MARKETS_INDEX.get(ident_key) or TOP_MARKETS_INDEX.get(ident_low)
        if row:
            return row

    return None


def refresh_single_market(identifier: Any) -> Optional[Dict[str, Any]]:
    """Force-refresh one coin price from CoinGecko and update caches/indexes.

    Used by /tokens/{id}/header?refresh=true for coin detail price refresh.
    """
    current = top_market_by_identifier(identifier, allow_network=False)
    cg_id = key((current or {}).get("id") or (current or {}).get("coingecko_id") or identifier)
    if not cg_id:
        return current

    data = cg_get(
        "/coins/markets",
        {
            "vs_currency": "usd",
            "ids": cg_id,
            "order": "market_cap_desc",
            "per_page": 1,
            "page": 1,
            "sparkline": "true",
            "price_change_percentage": "24h,7d,30d",
        },
        timeout=COINGECKO_TIMEOUT,
    )
    if not isinstance(data, list) or not data:
        return current

    fresh = normalize_market_row(data[0])
    now = time.time()
    cache_set(MARKET_CACHE, cg_id, {"ts": now, "data": fresh})

    # Replace this coin inside the top cache so list/search/detail all see it.
    rows = cache_get(TOP_MARKETS_CACHE, "rows") or []
    replaced = False
    for i, row in enumerate(rows):
        if key(row.get("id") or row.get("coingecko_id")) == cg_id:
            rows[i] = fresh
            replaced = True
            break
    if not replaced and rows:
        rows.append(fresh)

    if rows:
        cache_update(TOP_MARKETS_CACHE, {"ts": now, "rows": rows[:APP_TOKEN_LIMIT]})
        rebuild_market_index()
        try:
            LIGHT_ROW_INDEX[cg_id] = light_row_from_market(fresh)
        except Exception:
            pass

    # Clear live-value caches because future unlock USD depends on price.
    cache_pop(DETAIL_CACHE, cg_id, None)
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
    cache_clear(EVENTS_CACHE)
    cache_clear(SEARCH_CACHE)
    NEWS_ARTICLE_CACHE.clear()
    APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
    _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
    return fresh


def fallback_market(raw: Dict[str, Any], cg_id: str = "") -> Dict[str, Any]:
    t = get_dict(raw, "token")
    md = get_dict(raw, "market_data")
    lm = get_dict(raw, "live_market_data")
    ss = get_dict(raw, "supply_status")
    gm = get_dict(raw, "global_metrics")
    price = first_num(t.get("live_price"), md.get("live_price"), md.get("price"), lm.get("price_raw"), lm.get("current_price"), raw.get("price"))
    market_cap = first_num(md.get("market_cap"), lm.get("market_cap_raw"), raw.get("market_cap"))
    fdv = first_num(md.get("fdv"), lm.get("fdv_raw"), raw.get("fdv"))
    volume = first_num(md.get("volume_24h"), lm.get("volume_24h_raw"), raw.get("volume_24h"))
    circ = first_num(md.get("circulating_supply"), ss.get("circulating_supply"), gm.get("circulating_supply"), lm.get("circulating_supply_raw"), raw.get("circulating_supply"))
    total = first_num(md.get("total_supply"), ss.get("total_supply"), gm.get("total_supply"), lm.get("total_supply_raw"), raw.get("total_supply"))
    max_raw = first_num(md.get("max_supply"), ss.get("max_supply"), gm.get("max_supply"), lm.get("max_supply_raw"), raw.get("max_supply"))
    max_effective = first_num(max_raw, total, circ)
    return {
        "source": "fallback",
        "id": cg_id or t.get("id") or raw.get("id"),
        "coingecko_id": cg_id or t.get("coingecko_id") or md.get("coingecko_id") or raw.get("coingecko_id"),
        "name": t.get("name") or raw.get("name"),
        "symbol": s(t.get("symbol") or raw.get("symbol")).upper(),
        "image": t.get("logo") or raw.get("logo") or raw.get("image"),
        "logo": t.get("logo") or raw.get("logo") or raw.get("image"),
        "rank": t.get("rank") or raw.get("rank"),
        "price_raw": price,
        "price": price_fmt(price),
        "market_cap_raw": market_cap,
        "market_cap": usd(market_cap),
        "fdv_raw": fdv,
        "fdv": usd(fdv),
        "volume_24h_raw": volume,
        "volume_24h": usd(volume),
        "change_24h": first_num(md.get("change_24h"), raw.get("change_24h")),
        "change_7d": 0,
        "change_30d": 0,
        "circulating_supply_raw": circ,
        "total_supply_raw": total,
        "max_supply_raw": max_effective,
        "max_supply_original_raw": max_raw,
        "max_supply_available": bool(max_raw),
        "sparkline_7d": [],
        "last_updated_at": int(time.time()),
    }


def get_market(cg_id: str, raw: Optional[Dict[str, Any]] = None, preferred_row: Optional[Dict[str, Any]] = None, allow_network: bool = False) -> Dict[str, Any]:
    """Get market data without blocking the UI.

    Default allow_network=False prevents token-detail/search timeout.
    """
    cg_id = key(cg_id)
    raw = raw or {}
    if preferred_row:
        return preferred_row

    cached = top_market_by_identifier(cg_id, allow_network=False)
    if cached:
        return cached

    now = time.time()
    cached_market = cache_get(MARKET_CACHE, cg_id)
    if isinstance(cached_market, dict) and now - n(cached_market.get("ts"), 0.0) < PRICE_TTL:
        return cached_market.get("data")

    if not allow_network:
        out = fallback_market(raw, cg_id)
        if cg_id:
            cache_set(MARKET_CACHE, cg_id, {"ts": now, "data": out})
        return out

    data = cg_get(
        "/coins/markets",
        {
            "vs_currency": "usd",
            "ids": cg_id,
            "order": "market_cap_desc",
            "per_page": 1,
            "page": 1,
            "sparkline": "true",
            "price_change_percentage": "24h,7d,30d",
        },
    )
    if isinstance(data, list) and data:
        out = normalize_market_row(data[0])
    else:
        out = fallback_market(raw, cg_id)
    if cg_id:
        cache_set(MARKET_CACHE, cg_id, {"ts": now, "data": out})
    return out

# ============================================================
# ALLOCATIONS / SUPPLY
# ============================================================

def amount_from(a: Dict[str, Any], names: List[str]) -> float:
    for name in names:
        if name in a:
            return n(a.get(name))
    return 0.0


def normalize_allocations(raw: Dict[str, Any], symbol: str, live_price: float, max_supply: float) -> List[Dict[str, Any]]:
    arr = raw.get("allocations")
    if not isinstance(arr, list):
        arr = raw.get("unlock_by_allocation")
    if not isinstance(arr, list):
        return []
    out = []
    for i, a in enumerate(arr):
        if not isinstance(a, dict):
            continue
        allocated = amount_from(a, ["allocated_tokens", "allocated_amt", "allocated", "amount", "tokens", "token_amount", "allocation_amount"])
        unlocked = amount_from(a, ["unlocked_tokens", "unlocked_amt", "unlocked", "released_tokens", "released"])
        locked = amount_from(a, ["locked_tokens", "locked_amt", "locked", "remaining_locked", "unvested", "unreleased"])
        unclassified = amount_from(a, ["unclassified_tokens", "unclassified_amt", "unclassified", "unknown"])
        allocated_pct = n(a.get("allocated_pct") or a.get("percentage") or a.get("percent") or a.get("allocation_percentage")) or pct(allocated, max_supply)
        unlocked_pct = n(a.get("unlocked_pct") or a.get("unlocked_percent") or a.get("released_percent")) or (pct(unlocked, allocated) if allocated else 0)
        locked_pct = n(a.get("locked_pct") or a.get("locked_percent")) or (pct(locked, allocated) if allocated else 0)
        if allocated <= 0 and allocated_pct > 0 and max_supply > 0:
            allocated = max_supply * allocated_pct / 100.0
        if allocated > 0 and unlocked <= 0 and unlocked_pct > 0:
            unlocked = allocated * unlocked_pct / 100.0
        if allocated > 0 and locked <= 0 and locked_pct > 0:
            locked = allocated * locked_pct / 100.0
        if unclassified <= 0 and allocated > 0:
            unclassified = max(allocated - unlocked - locked, 0)
        unclassified_pct = n(a.get("unclassified_pct") or a.get("unclassified_percent")) or (pct(unclassified, allocated) if allocated else 0)
        is_reference = bool(a.get("is_reference")) or allocated == unlocked == locked == unclassified == 0
        status = a.get("status") or a.get("display_status")
        if not status:
            if is_reference:
                status = "reference_row"
            elif unclassified > 0 and unlocked == 0 and locked == 0:
                status = "unclassified"
            elif locked == 0 and unlocked > 0:
                status = "fully_unlocked"
            elif unlocked == 0 and locked > 0:
                status = "fully_locked"
            elif unlocked > 0 and locked > 0:
                status = "partially_unlocked"
            else:
                status = "needs_official_verification"
        out.append(
            {
                "id": a.get("id") or i + 1,
                "name": a.get("name") or a.get("allocation") or a.get("category") or a.get("bucket") or f"Allocation {i + 1}",
                "allocated_amt": allocated,
                "allocated_amt_fmt": tok(allocated, symbol),
                "allocated_pct": allocated_pct,
                "allocated_usd": allocated * live_price,
                "allocated_usd_fmt": usd(allocated * live_price),
                "unlocked_amt": unlocked,
                "unlocked_amt_fmt": tok(unlocked, symbol),
                "unlocked_pct": unlocked_pct,
                "unlocked_usd": unlocked * live_price,
                "unlocked_usd_fmt": usd(unlocked * live_price),
                "locked_amt": locked,
                "locked_amt_fmt": tok(locked, symbol),
                "locked_pct": locked_pct,
                "locked_usd": locked * live_price,
                "locked_usd_fmt": usd(locked * live_price),
                "unclassified_amt": unclassified,
                "unclassified_amt_fmt": tok(unclassified, symbol),
                "unclassified_pct": unclassified_pct,
                "unclassified_usd": unclassified * live_price,
                "unclassified_usd_fmt": usd(unclassified * live_price),
                "status": status,
                "display_status": status,
                "is_reference": is_reference,
                "reason": a.get("reason") or a.get("note") or "",
                "raw": a,
            }
        )
    return out


def coingecko_default_allocations(mkt: Dict[str, Any], symbol: str, live_price: float) -> List[Dict[str, Any]]:
    circ = n(mkt.get("circulating_supply_raw"))
    total = n(mkt.get("total_supply_raw"))
    max_supply = n(mkt.get("max_supply_raw"))
    base = first_num(max_supply, total, circ)
    if base <= 0:
        return []
    unlocked = clamp(circ, 0, base)
    locked = max(base - unlocked, 0)
    rows = []
    if unlocked > 0:
        rows.append(
            {
                "id": 1,
                "name": "Circulating Supply",
                "allocated_amt": unlocked,
                "allocated_amt_fmt": tok(unlocked, symbol),
                "allocated_pct": pct(unlocked, base),
                "allocated_usd": unlocked * live_price,
                "allocated_usd_fmt": usd(unlocked * live_price),
                "unlocked_amt": unlocked,
                "unlocked_amt_fmt": tok(unlocked, symbol),
                "unlocked_pct": 100.0,
                "unlocked_usd": unlocked * live_price,
                "unlocked_usd_fmt": usd(unlocked * live_price),
                "locked_amt": 0.0,
                "locked_amt_fmt": tok(0, symbol),
                "locked_pct": 0.0,
                "locked_usd": 0.0,
                "locked_usd_fmt": usd(0),
                "unclassified_amt": 0.0,
                "unclassified_amt_fmt": tok(0, symbol),
                "unclassified_pct": 0.0,
                "unclassified_usd": 0.0,
                "unclassified_usd_fmt": usd(0),
                "status": "fully_unlocked",
                "display_status": "fully_unlocked",
                "is_reference": False,
                "reason": "CoinGecko circulating supply is treated as currently unlocked for app display when no manual unlock schedule is available.",
                "raw": {},
            }
        )
    if locked > 0:
        rows.append(
            {
                "id": 2,
                "name": "Non Circulating Supply",
                "allocated_amt": locked,
                "allocated_amt_fmt": tok(locked, symbol),
                "allocated_pct": pct(locked, base),
                "allocated_usd": locked * live_price,
                "allocated_usd_fmt": usd(locked * live_price),
                "unlocked_amt": 0.0,
                "unlocked_amt_fmt": tok(0, symbol),
                "unlocked_pct": 0.0,
                "unlocked_usd": 0.0,
                "unlocked_usd_fmt": usd(0),
                "locked_amt": locked,
                "locked_amt_fmt": tok(locked, symbol),
                "locked_pct": 100.0,
                "locked_usd": locked * live_price,
                "locked_usd_fmt": usd(locked * live_price),
                "unclassified_amt": 0.0,
                "unclassified_amt_fmt": tok(0, symbol),
                "unclassified_pct": 0.0,
                "unclassified_usd": 0.0,
                "unclassified_usd_fmt": usd(0),
                "status": "fully_locked",
                "display_status": "fully_locked",
                "is_reference": False,
                "reason": "Difference between max or total supply and circulating supply. This is a CoinGecko fallback, not an official vesting schedule.",
                "raw": {},
            }
        )
    return rows


def build_supply_status(raw: Dict[str, Any], mkt: Dict[str, Any], allocs: List[Dict[str, Any]], symbol: str) -> Dict[str, Any]:
    gm = get_dict(raw, "global_metrics")
    ss = get_dict(raw, "supply_status")
    md = get_dict(raw, "market_data")
    token = get_dict(raw, "token")

    raw_tracked_pct = first_num_allow_zero(gm.get("total_tracked_pct"), ss.get("total_tracked_pct"), raw.get("total_tracked_pct"))
    raw_unlocked_pct = first_num(gm.get("total_unlocked_pct"), gm.get("unlocked_pct"), ss.get("unlocked_pct"), ss.get("total_unlocked_pct"))
    raw_locked_pct = first_num(gm.get("total_locked_pct"), gm.get("locked_pct"), ss.get("locked_pct"), ss.get("total_locked_pct"))
    raw_pct_sum_is_full = abs((raw_unlocked_pct + raw_locked_pct) - 100.0) <= 0.05 or abs(raw_tracked_pct - 100.0) <= 0.05

    allocated_sum = sum(n(a.get("allocated_amt")) for a in allocs)
    unlocked_sum = sum(n(a.get("unlocked_amt")) for a in allocs)
    locked_sum = sum(n(a.get("locked_amt")) for a in allocs)
    unclassified_sum = sum(n(a.get("unclassified_amt")) for a in allocs)

    max_supply_original = first_num(mkt.get("max_supply_original_raw"), ss.get("max_supply"), gm.get("max_supply"), md.get("max_supply"), token.get("max_supply"), raw.get("max_supply"))
    total_supply = first_num(mkt.get("total_supply_raw"), ss.get("total_supply"), gm.get("total_supply"), md.get("total_supply"), token.get("fallback_total_supply"), token.get("total_supply"), raw.get("total_supply"))
    circ = first_num(mkt.get("circulating_supply_raw"), ss.get("circulating_supply"), gm.get("circulating_supply"), md.get("circulating_supply"), token.get("fallback_circulating_supply"), token.get("circulating_supply"), raw.get("circulating_supply"))
    max_supply = first_num(mkt.get("max_supply_raw"), ss.get("max_supply"), gm.get("max_supply"), md.get("max_supply"), token.get("max_supply"), raw.get("max_supply"), total_supply)

    allocated = first_num(ss.get("allocated_total"), gm.get("allocated_total"), raw.get("allocated_total"), allocated_sum, total_supply, max_supply)
    unlocked = first_num(ss.get("unlocked_total"), gm.get("unlocked_total"), gm.get("total_unlocked_amt"), raw.get("total_unlocked_amt"), unlocked_sum, circ)
    locked = first_num(ss.get("locked_total"), gm.get("locked_total"), gm.get("total_locked_amt"), raw.get("total_locked_amt"), locked_sum)
    if locked <= 0 and allocated > 0 and unlocked > 0:
        locked = max(allocated - unlocked, 0.0)

    base = first_num(allocated, total_supply, max_supply, circ)
    if raw_pct_sum_is_full:
        unclassified = 0.0
    else:
        unclassified = first_num_allow_zero(ss.get("unclassified_total"), gm.get("unclassified_total"), raw.get("unclassified_total"), unclassified_sum)
        if unclassified <= 0 and base and (unlocked > 0 or locked > 0):
            gap = max(base - unlocked - locked, 0)
            unclassified = 0.0 if pct(gap, base) < 0.01 else gap

    unlocked_pct = first_num(ss.get("unlocked_pct"), gm.get("unlocked_pct"), gm.get("total_unlocked_pct"), raw_unlocked_pct, pct(unlocked, base))
    locked_pct = first_num(ss.get("locked_pct"), gm.get("locked_pct"), gm.get("total_locked_pct"), raw_locked_pct, pct(locked, base))
    unclassified_pct = 0.0 if raw_pct_sum_is_full else first_num_allow_zero(ss.get("unclassified_pct"), gm.get("unclassified_pct"), pct(unclassified, base))

    if abs((unlocked_pct + locked_pct) - 100.0) <= 0.05:
        unclassified = 0.0
        unclassified_pct = 0.0

    return {
        "max_supply": max_supply,
        "max_supply_raw": max_supply,
        "max_supply_original": max_supply_original,
        "max_supply_available": bool(max_supply_original),
        "max_supply_fmt": tok(max_supply, symbol) if max_supply else (token.get("max_supply_label") or "Not available"),
        "total_supply": total_supply,
        "total_supply_raw": total_supply,
        "total_supply_fmt": tok(total_supply, symbol) if total_supply else "Not available",
        "circulating_supply": circ,
        "circulating_supply_raw": circ,
        "circulating_supply_fmt": tok(circ, symbol),
        "allocated_total": allocated,
        "allocated_total_fmt": tok(allocated, symbol),
        "unlocked_total": unlocked,
        "unlocked_total_fmt": tok(unlocked, symbol),
        "locked_total": locked,
        "locked_total_fmt": tok(locked, symbol),
        "unclassified_total": unclassified,
        "unclassified_total_fmt": tok(unclassified, symbol),
        "unlocked_pct": unlocked_pct,
        "locked_pct": locked_pct,
        "unclassified_pct": unclassified_pct,
        "reason_for_unlocked_supply": ss.get("reason_for_unlocked_supply") or "Unlocked supply means tokens that are circulating or already passed unlock schedules. For CoinGecko-only tokens, circulating supply is used as fallback unlocked amount.",
        "reason_for_locked_supply": ss.get("reason_for_locked_supply") or "Locked supply means tokens not currently circulating or still restricted by vesting, cliff, treasury, or lockup logic.",
        "reason_for_unclassified_supply": ss.get("reason_for_unclassified_supply") or "Unclassified supply is hidden when manual unlocked plus locked percentages already equal 100%.",
        "circulating_supply_warning": "",
        "show_global_warning": False,
        "warnings": [],
        "circulating_vs_unlocked_gap": circ - unlocked,
        "official_tracked_pct_used": raw_tracked_pct,
    }

def build_unclassified_info(raw: Dict[str, Any], overlay: Dict[str, Any], st: Dict[str, Any], symbol: str) -> Dict[str, Any]:
    src = get_dict(raw, "unclassified_info")
    if isinstance(overlay.get("unclassified_info"), dict):
        src = {**src, **overlay["unclassified_info"]}
    amount = first_num_allow_zero(src.get("amount_tokens"), src.get("amount"), n(st.get("unclassified_total")))
    has = amount > 0
    if has:
        reason = src.get("reason") or overlay.get("unclassified_reason") or st.get("reason_for_unclassified_supply") or "This supply cannot be clearly mapped to locked or unlocked from available schedules."
    else:
        reason = "No unclassified supply."
    return {
        "show_info_button": has,
        "has_unclassified": has,
        "amount_tokens": amount,
        "amount_tokens_fmt": tok(amount, symbol),
        "amount": amount,
        "amount_fmt": tok(amount, symbol),
        "percentage_of_max_supply": n(st.get("unclassified_pct")),
        "percentage": n(st.get("unclassified_pct")),
        "reason": reason,
        "button": {
            "enabled": has,
            "label": "Info",
            "title": "Unclassified Supply",
            "message": reason if has else "",
        },
        "modal": {
            "enabled": has,
            "title": "Unclassified Supply Explanation",
            "body": reason if has else "",
        },
    }


# ============================================================
# EVENTS
# ============================================================

def allocation_token_amount(a: Dict[str, Any]) -> float:
    return first_num(a.get("tokens"), a.get("amount_tokens"), a.get("amount"), a.get("unlock_amount"), a.get("total_tokens"))


def event_amount(e: Dict[str, Any]) -> float:
    allocs = e.get("allocations")
    if isinstance(allocs, list) and allocs:
        total = 0.0
        for a in allocs:
            if isinstance(a, dict):
                total += allocation_token_amount(a)
        if total > 0:
            return total
    return first_num(e.get("total_tokens"), e.get("amount_tokens"), e.get("amount"), e.get("tokens"), e.get("unlock_amount"))



def attach_event_navigation_fields(ev: Dict[str, Any]) -> Dict[str, Any]:
    """Make every calendar/unlock event directly clickable in the app."""
    token = ev.get("token") if isinstance(ev.get("token"), dict) else {}

    coin_id = key(
        token.get("coingecko_id")
        or token.get("id")
        or ev.get("coingecko_id")
        or ev.get("coin_id")
        or ev.get("token_id")
        or ev.get("symbol")
        or ev.get("name")
    )
    if not coin_id:
        return ev

    symbol = s(token.get("symbol") or ev.get("symbol")).upper()
    coin_name = s(token.get("name") or ev.get("coin_name") or ev.get("name") or symbol or coin_id)
    original_name = s(ev.get("name"))
    if original_name and original_name != coin_name:
        ev.setdefault("event_name", original_name)

    encoded = quote_plus(coin_id)
    logo = token.get("logo") or token.get("image") or ev.get("logo") or ev.get("image") or ""

    ev.update(
        {
            "coin_id": coin_id,
            "coingecko_id": coin_id,
            "token_id": coin_id,
            "symbol": symbol,
            "name": coin_name,
            "coin_name": coin_name,
            "logo": logo,
            "image": logo,
            "detail_endpoint": f"/tokens/{encoded}",
            "chart_endpoint": f"/tokens/{encoded}/chart?range=7d",
            "events_endpoint": f"/tokens/{encoded}/events",
            "api_v1_detail_endpoint": f"/api/v1/tokens/{encoded}",
            "api_v1_chart_endpoint": f"/api/v1/tokens/{encoded}/chart?range=7d",
            "api_v1_events_endpoint": f"/api/v1/tokens/{encoded}/events",
            "clickable": True,
            "click_action": {
                "type": "open_coin_detail",
                "coin_id": coin_id,
                "detail_endpoint": f"/api/v1/tokens/{encoded}",
            },
        }
    )
    return ev


def normalize_event(e: Dict[str, Any], symbol: str, live_price: float, token: Dict[str, Any]) -> Dict[str, Any]:
    ev = copy.deepcopy(e)
    d = parse_date(ev.get("date") or ev.get("unlock_date") or ev.get("event_date"))
    today = today_date()
    left = None
    is_past = False
    if d:
        left = (d - today).days
        is_past = left < 0
        ev.update(
            {
                "date": d.isoformat(),
                "date_formatted": ev.get("date_formatted") or d.strftime("%b %d, %Y"),
                "days_left": left,
                "is_today": left == 0,
                "is_past": left < 0,
                "is_future": left > 0,
                "is_upcoming": left >= 0,
            }
        )

    total = event_amount(ev)
    value_info = resolve_event_price_and_usd(ev, total, live_price, is_past)
    price_used = value_info.get("price_used")

    allocation_rows = []
    for a in ev.get("allocations", []) or []:
        if isinstance(a, dict):
            aa = copy.deepcopy(a)
            t = allocation_token_amount(aa)
            alloc_value_info = resolve_event_price_and_usd(aa, t, live_price, is_past)
            # If allocation has no own historical price/value, use parent event historical price when available.
            if is_past and not alloc_value_info.get("usd_available") and price_used:
                alloc_value_info = {
                    **alloc_value_info,
                    "price_used": price_used,
                    "price_used_fmt": price_fmt(price_used),
                    "total_usd": t * price_used,
                    "total_usd_fmt": usd(t * price_used),
                    "usd_available": True,
                    "price_type": "historical_event_date_price_from_parent_event",
                }
            aa["tokens"] = t
            aa["tokens_fmt"] = tok(t, symbol)
            aa["usd_value"] = alloc_value_info.get("total_usd")
            aa["usd_value_fmt"] = alloc_value_info.get("total_usd_fmt")
            aa["price_used"] = alloc_value_info.get("price_used")
            aa["price_used_fmt"] = alloc_value_info.get("price_used_fmt")
            aa["price_type"] = alloc_value_info.get("price_type")
            aa["usd_available"] = alloc_value_info.get("usd_available")
            # Backward-compatible names for frontend.
            aa["live_price_used"] = alloc_value_info.get("price_used")
            aa["live_price_used_fmt"] = alloc_value_info.get("price_used_fmt")
            allocation_rows.append(aa)
    if allocation_rows:
        ev["allocations"] = allocation_rows

    names = []
    for a in ev.get("allocations", []) or []:
        if isinstance(a, dict) and a.get("name"):
            names.append(s(a.get("name")))
    if ev.get("allocation"):
        names.append(s(ev.get("allocation")))

    ev.update(
        {
            "token": token,
            "total_tokens": total,
            "total_tokens_fmt": tok(total, symbol),
            "price_used": value_info.get("price_used"),
            "price_used_fmt": value_info.get("price_used_fmt"),
            "price_type": value_info.get("price_type"),
            "usd_available": value_info.get("usd_available"),
            "live_price_used": value_info.get("price_used"),
            "live_price_used_fmt": value_info.get("price_used_fmt"),
            "total_usd": value_info.get("total_usd"),
            "total_usd_fmt": value_info.get("total_usd_fmt"),
            "unlock_day_dollar_value": value_info.get("total_usd"),
            "unlock_day_dollar_value_fmt": value_info.get("total_usd_fmt"),
            "current_value_usd": total * live_price if total > 0 and live_price > 0 else 0.0,
            "current_value_usd_fmt": usd(total * live_price if total > 0 and live_price > 0 else 0.0),
            "usd_formula": value_info.get("usd_formula"),
            "usd_refresh_rule": value_info.get("usd_refresh_rule"),
            "allocation_names": uniq(names),
        }
    )
    attach_event_navigation_fields(ev)
    return ev

def event_source_list(raw: Dict[str, Any]) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []

    direct_keys = [
        "all_events",
        "events",
        "unlock_events",
        "vesting_events",
        "token_unlocks",
        "unlock_schedule",
        "schedule",
        "past_events",
        "today_events",
        "future_events",
        "past_unlocks",
        "today_unlocks",
        "future_unlocks",
    ]

    for k in direct_keys:
        v = raw.get(k)
        if isinstance(v, list):
            out += [x for x in v if isinstance(x, dict)]

    nxt = raw.get("next_unlock")
    if isinstance(nxt, dict):
        out.append(nxt)

    es = raw.get("events_summary")
    if isinstance(es, dict):
        nxt2 = es.get("next_unlock")
        if isinstance(nxt2, dict):
            out.append(nxt2)

    for parent_key in ["app_views", "raw_master_data"]:
        parent = raw.get(parent_key)
        if isinstance(parent, dict):
            for k in direct_keys:
                v = parent.get(k)
                if isinstance(v, list):
                    out += [x for x in v if isinstance(x, dict)]
            nxt3 = parent.get("next_unlock")
            if isinstance(nxt3, dict):
                out.append(nxt3)

    seen = set()
    clean: List[Dict[str, Any]] = []

    for e in out:
        d = s(e.get("date") or e.get("unlock_date") or e.get("event_date"))
        amt = str(event_amount(e))
        alloc = s(e.get("allocation") or e.get("name") or e.get("title"))
        ident = (d, amt, alloc)

        if ident not in seen:
            seen.add(ident)
            clean.append(e)

    return clean


def split_events(
    raw: Dict[str, Any],
    symbol: str,
    live_price: float,
    token: Dict[str, Any],
) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]], List[Dict[str, Any]], List[Dict[str, Any]]]:
    source = event_source_list(raw)

    all_events = [
        normalize_event(e, symbol, live_price, token)
        for e in source
        if isinstance(e, dict)
    ]

    all_events = [e for e in all_events if parse_date(e.get("date")) is not None]
    all_events.sort(key=lambda x: s(x.get("date") or "9999-99-99"))

    past = [e for e in all_events if e.get("is_past")]
    today_rows = [e for e in all_events if e.get("is_today")]
    future = [
        e for e in all_events
        if not e.get("is_past") and not e.get("is_today")
    ]

    return past, today_rows, future, all_events


def quick_next_unlock(raw: Dict[str, Any], symbol: str, live_price: float, token: Dict[str, Any]) -> Dict[str, Any]:
    candidates = []
    if isinstance(raw.get("next_unlock"), dict):
        candidates.append(raw["next_unlock"])
    if isinstance(raw.get("today_events"), list):
        candidates += [x for x in raw["today_events"] if isinstance(x, dict)]
    if isinstance(raw.get("future_events"), list):
        candidates += [x for x in raw["future_events"] if isinstance(x, dict)]
    if isinstance(raw.get("all_events"), list):
        candidates += [x for x in raw["all_events"] if isinstance(x, dict)]
    today = today_date()
    parsed = []
    for e in candidates:
        d = parse_date(e.get("date") or e.get("unlock_date") or e.get("event_date"))
        if d and d >= today:
            parsed.append((d, e))
    if not parsed:
        return {}
    parsed.sort(key=lambda x: x[0])
    return normalize_event(copy.deepcopy(parsed[0][1]), symbol, live_price, token)




# ============================================================
# TGE SECTION
# ============================================================

def raw_tge_dict(raw: Dict[str, Any]) -> Dict[str, Any]:
    """Find the TGE object from corrected token JSON, master backup, or nested app/raw data."""
    candidates: List[Dict[str, Any]] = []

    def add_obj(obj: Any) -> None:
        if isinstance(obj, dict):
            candidates.append(obj)

    add_obj(raw)
    add_obj(get_dict(raw, "app_views"))
    add_obj(get_dict(raw, "raw_master_data"))

    app_views = get_dict(raw, "app_views")
    for k in ["detail", "token_detail", "app", "summary", "token"]:
        add_obj(get_dict(app_views, k))

    raw_master = get_dict(raw, "raw_master_data")
    for k in ["detail", "token_detail", "app", "summary", "token"]:
        add_obj(get_dict(raw_master, k))

    for obj in candidates:
        tge = obj.get("tge") if isinstance(obj, dict) else None
        if isinstance(tge, dict) and tge:
            return copy.deepcopy(tge)

    # Some master backups store TGE fields flat instead of inside a tge object.
    flat_keys = [
        "tge_date", "launch_date", "genesis_date", "tokens_at_tge", "tge_tokens",
        "initial_circulating_supply", "tge_price", "price_at_tge", "tge_total_usd",
    ]
    flat: Dict[str, Any] = {}
    for obj in candidates:
        for k in flat_keys:
            if isinstance(obj, dict) and obj.get(k) not in [None, "", "N/A", "n/a"]:
                flat[k] = obj.get(k)
    return flat


def tge_date_from_raw(raw: Dict[str, Any], all_events: Optional[List[Dict[str, Any]]] = None) -> Optional[date]:
    tge = raw_tge_dict(raw)
    token = get_dict(raw, "token")
    d = parse_date(
        tge.get("date")
        or tge.get("tge_date")
        or tge.get("launch_date")
        or tge.get("genesis_date")
        or raw.get("tge_date")
        or raw.get("launch_date")
        or raw.get("genesis_date")
        or token.get("tge_date")
        or token.get("launch_date")
        or token.get("genesis_date")
    )
    if d:
        return d
    for e in all_events or []:
        title = low(e.get("title") or e.get("name") or e.get("event") or e.get("type") or e.get("allocation"))
        event_type = low(e.get("event_type") or e.get("type"))
        if e.get("is_tge") is True or event_type == "tge" or "tge" in title or "token generation event" in title or "genesis" in title or "launch" in title:
            d = parse_date(e.get("date") or e.get("unlock_date") or e.get("event_date"))
            if d:
                return d
    return None

def alloc_tge_amount(a: Dict[str, Any], allocated: float) -> float:
    """Extract tokens unlocked/available at TGE from many possible official JSON key styles."""
    direct = first_num(
        a.get("tge_tokens"),
        a.get("tokens_at_tge"),
        a.get("tge_unlocked_tokens"),
        a.get("unlocked_at_tge_tokens"),
        a.get("initial_unlock_tokens"),
        a.get("initial_unlocked_tokens"),
        a.get("tge_unlock_amount"),
        a.get("tge_amount"),
    )
    if direct > 0:
        return direct
    pct_val = first_num(
        a.get("tge_pct"),
        a.get("tge_percent"),
        a.get("tge_unlock_pct"),
        a.get("tge_unlock_percent"),
        a.get("initial_unlock_pct"),
        a.get("initial_unlock_percent"),
        a.get("unlocked_at_tge_pct"),
        a.get("unlocked_at_tge_percent"),
    )
    if allocated > 0 and pct_val > 0:
        return allocated * pct_val / 100.0
    txt = low(a.get("vesting") or a.get("unlock_schedule") or a.get("note") or a.get("reason") or a.get("status"))
    if allocated > 0 and ("100% at tge" in txt or "100% unlocked at tge" in txt or "fully unlocked at tge" in txt):
        return allocated
    return 0.0


def build_tge_section(
    raw: Dict[str, Any],
    symbol: str,
    live_price: float,
    token: Dict[str, Any],
    allocs: List[Dict[str, Any]],
    all_events: List[Dict[str, Any]],
    st: Dict[str, Any],
) -> Dict[str, Any]:
    """
    App-ready TGE section for token detail page.
    Shows launch/TGE date, TGE token unlock, allocated/locked/unlocked/unclassified supply,
    allocation-by-allocation TGE rows, and matching TGE events.
    """
    tge_raw = raw_tge_dict(raw)
    d = tge_date_from_raw(raw, all_events)
    tge_events = []
    if d:
        for e in all_events:
            ed = parse_date(e.get("date"))
            if ed == d:
                tge_events.append(e)

    # TGE total from official tge object first, then same-day events, then allocation TGE fields.
    tge_total = first_num(
        tge_raw.get("tokens"),
        tge_raw.get("amount"),
        tge_raw.get("total_tokens"),
        tge_raw.get("tokens_at_tge"),
        tge_raw.get("tokens_unlocked_at_tge"),
        tge_raw.get("tge_tokens"),
        tge_raw.get("tge_total_unlocked"),
        tge_raw.get("tge_unlock_tokens"),
        tge_raw.get("initial_circulating_supply"),
        tge_raw.get("initial_unlock_tokens"),
        raw.get("tge_tokens"),
        raw.get("tokens_at_tge"),
    )
    if tge_total <= 0 and tge_events:
        tge_total = sum(n(e.get("total_tokens")) for e in tge_events)

    rows = []
    rows_tge_sum = 0.0
    for i, a in enumerate(allocs):
        allocated = n(a.get("allocated_amt"))
        tge_amt = alloc_tge_amount(a.get("raw") if isinstance(a.get("raw"), dict) else a, allocated)
        if tge_amt <= 0 and d and tge_events:
            # Match same-day TGE event allocation rows by name.
            aname = low(a.get("name"))
            for ev in tge_events:
                for ea in ev.get("allocations", []) or []:
                    if isinstance(ea, dict) and aname and aname == low(ea.get("name")):
                        tge_amt += n(ea.get("tokens"))
        rows_tge_sum += tge_amt
        remaining_locked_tge = max(allocated - tge_amt, 0.0) if allocated > 0 else 0.0
        rows.append({
            "id": a.get("id") or i + 1,
            "name": a.get("name") or f"Allocation {i + 1}",
            "allocated_amt": allocated,
            "allocated_amt_fmt": tok(allocated, symbol),
            "allocated_pct": n(a.get("allocated_pct")),
            "tge_unlocked_amt": tge_amt,
            "tge_unlocked_amt_fmt": tok(tge_amt, symbol),
            "tge_unlocked_pct_of_allocation": pct(tge_amt, allocated) if allocated else 0.0,
            "locked_after_tge_amt": remaining_locked_tge,
            "locked_after_tge_amt_fmt": tok(remaining_locked_tge, symbol),
            "locked_after_tge_pct_of_allocation": pct(remaining_locked_tge, allocated) if allocated else 0.0,
            "status_at_tge": "unlocked_at_tge" if tge_amt > 0 else "locked_or_not_unlocked_at_tge",
            "vesting_after_tge": (a.get("raw") or {}).get("vesting") if isinstance(a.get("raw"), dict) else a.get("vesting"),
        })
    if tge_total <= 0 and rows_tge_sum > 0:
        tge_total = rows_tge_sum

    base_supply = first_num(st.get("max_supply"), st.get("total_supply"), st.get("allocated_total"))

    # IMPORTANT FIX:
    # TGE price/value must come from manual/master backup data only.
    # Do not use live price here, because TGE is a historical launch value.
    tge_price_info = resolve_tge_price_and_usd_from_data(raw, tge_raw, tge_events, tge_total)

    return {
        "available": bool(d or tge_raw or tge_total > 0 or rows_tge_sum > 0),
        "title": "TGE / Launch Supply Details",
        "date": d.isoformat() if d else None,
        "date_formatted": d.strftime("%b %d, %Y") if d else "Not available",
        "days_since_tge": (today_date() - d).days if d else None,
        "source_note": "Built from token tge object, same-date TGE events, and allocation initial unlock fields.",
        "tge_total_unlocked": tge_total,
        "tge_total_unlocked_fmt": tok(tge_total, symbol),
        "tge_total_unlocked_pct_of_supply": pct(tge_total, base_supply) if base_supply else 0.0,
        "tge_price_used": tge_price_info.get("price_used"),
        "tge_price_used_fmt": tge_price_info.get("price_used_fmt"),
        "tge_price_type": tge_price_info.get("price_type"),
        "tge_usd_available": tge_price_info.get("usd_available"),
        "tge_total_usd": tge_price_info.get("total_usd"),
        "tge_total_usd_fmt": tge_price_info.get("total_usd_fmt"),
        "allocated_supply_at_tge": n(st.get("allocated_total")),
        "allocated_supply_at_tge_fmt": tok(st.get("allocated_total"), symbol),
        "unlocked_supply_at_tge": tge_total,
        "unlocked_supply_at_tge_fmt": tok(tge_total, symbol),
        "locked_supply_after_tge": max(base_supply - tge_total, 0.0) if base_supply else 0.0,
        "locked_supply_after_tge_fmt": tok(max(base_supply - tge_total, 0.0), symbol) if base_supply else "Not available",
        "unclassified_supply_at_tge": n(st.get("unclassified_total")),
        "unclassified_supply_at_tge_fmt": tok(st.get("unclassified_total"), symbol),
        "allocation_rows": rows,
        "events_on_tge_date": tge_events,
        "raw_tge": tge_raw,
        "cards": [
            {"title": "TGE Date", "value": d.isoformat() if d else None, "display": d.strftime("%b %d, %Y") if d else "Not available"},
            {"title": "Unlocked at TGE", "value": tge_total, "display": tok(tge_total, symbol), "percentage": pct(tge_total, base_supply) if base_supply else 0.0},
            {"title": "Locked After TGE", "value": max(base_supply - tge_total, 0.0) if base_supply else 0.0, "display": tok(max(base_supply - tge_total, 0.0), symbol) if base_supply else "Not available"},
            {"title": "TGE Value", "value": tge_price_info.get("total_usd"), "display": tge_price_info.get("total_usd_fmt")},
        ],
    }


# ============================================================
# BUILD DETAIL AND LIST ROWS
# ============================================================

def build_detail(identifier: str, market_row: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    ident = key(identifier)
    cache_key = f"{ident}:{market_row.get('id') if market_row else ''}"
    now = time.time()
    cached_detail = cache_get(DETAIL_CACHE, cache_key)
    if isinstance(cached_detail, dict) and now - n(cached_detail.get("ts"), 0.0) < PRICE_TTL:
        return cached_detail.get("data")
    if market_row is None:
        market_row = top_market_by_identifier(identifier)
        if market_row is None:
            market_row = live_cmc_token_lookup(identifier)
    # Prefer exact market identifiers before user text aliases. This prevents a
    # request like /bitcoin/chart from being captured by an unrelated manual
    # token whose symbol is BITCOIN.
    lookup_ids = []
    if market_row:
        lookup_ids += [market_row.get("id"), market_row.get("coingecko_id"), market_row.get("cmc_slug"), market_row.get("cmc_id"), market_row.get("contract_address")]
    lookup_ids += [identifier]
    if market_row:
        lookup_ids += [market_row.get("symbol"), market_row.get("name")]
    rec = None
    source = "coingecko_only"
    for x in uniq([s(v) for v in lookup_ids if s(v)]):
        candidate, candidate_source = find_manual_master(x)
        if candidate and manual_record_matches_market_row(candidate, market_row, identifier):
            rec, source = candidate, candidate_source
            break
    if rec:
        raw = copy.deepcopy(rec.get("data", {}))
        m = token_meta(raw)
    else:
        if not market_row:
            market_row = get_market(identifier)
        raw = {
            "token": {
                "id": market_row.get("id") or ident,
                "slug": market_row.get("id") or ident,
                "symbol": market_row.get("symbol") or s(identifier).upper(),
                "name": market_row.get("name") or s(identifier),
                "coingecko_id": market_row.get("id") or ident,
            }
        }
        m = token_meta(raw)
    if not rec and market_row and low(market_row.get("market_data_provider") or market_row.get("source")).startswith("cmc"):
        source = "cmc_live_lookup"
    cg_id = key((market_row or {}).get("id") or m.get("coingecko_id") or identifier)
    overlay = find_mechanism(cg_id, m)
    mkt = get_market(cg_id, raw, preferred_row=market_row)
    live_price = n(mkt.get("price_raw"))
    symbol = s(mkt.get("symbol") or m.get("symbol") or identifier).upper()
    rough = build_supply_status(raw, mkt, [], symbol)
    max_supply_for_alloc = n(rough.get("max_supply")) or n(rough.get("allocated_total")) or n(mkt.get("max_supply_raw"))
    allocs = normalize_allocations(raw, symbol, live_price, max_supply_for_alloc)
    if not allocs:
        allocs = coingecko_default_allocations(mkt, symbol, live_price)
    st = build_supply_status(raw, mkt, allocs, symbol)
    token = {
        "id": cg_id,
        "slug": cg_id,
        "symbol": symbol,
        "name": mkt.get("name") or m.get("name") or identifier,
        "coingecko_id": cg_id,
        "logo": mkt.get("image") or mkt.get("logo") or m.get("logo") or "",
        "image": mkt.get("image") or mkt.get("logo") or m.get("logo") or "",
        "rank": mkt.get("rank") or m.get("rank"),
        "contract_address": m.get("contract_address") or "",
        "has_unlock_data": bool(rec),
        "has_supply_mechanism": bool(overlay),
        "data_source_internal": source,
    }
    past, today_rows, future, all_events = split_events(raw, symbol, live_price, token)
    next_unlock = today_rows[0] if today_rows else (future[0] if future else quick_next_unlock(raw, symbol, live_price, token))
    uninfo = build_unclassified_info(raw, overlay, st, symbol)
    tge_section = build_tge_section(raw, symbol, live_price, token, allocs, all_events, st)

    def total_tokens(evs: List[Dict[str, Any]]) -> float:
        return sum(n(e.get("total_tokens")) for e in evs)

    def total_usd_value(evs: List[Dict[str, Any]]) -> float:
        return sum(n(e.get("total_usd")) for e in evs)

    pie = []
    for label, amount_key, pct_key in [("Unlocked", "unlocked_total", "unlocked_pct"), ("Locked", "locked_total", "locked_pct")]:
        amt = n(st.get(amount_key))
        pie.append(
            {
                "label": label,
                "value_pct": n(st.get(pct_key)),
                "value_amt": amt,
                "value_amt_fmt": tok(amt, symbol),
                "value_usd": amt * live_price,
                "value_usd_fmt": usd(amt * live_price),
                "live_price_used": live_price,
                "live_price_used_fmt": price_fmt(live_price),
            }
        )
    if n(st.get("unclassified_total")) > 0:
        amt = n(st.get("unclassified_total"))
        pie.append(
            {
                "label": "Unclassified",
                "value_pct": n(st.get("unclassified_pct")),
                "value_amt": amt,
                "value_amt_fmt": tok(amt, symbol),
                "value_usd": amt * live_price,
                "value_usd_fmt": usd(amt * live_price),
                "live_price_used": live_price,
                "live_price_used_fmt": price_fmt(live_price),
            }
        )
    supply_cards = [
        {"title": "Max Supply", "value": st.get("max_supply"), "value_fmt": st.get("max_supply_fmt"), "display": st.get("max_supply_fmt")},
        {"title": "Total Supply", "value": st.get("total_supply"), "value_fmt": st.get("total_supply_fmt"), "display": st.get("total_supply_fmt")},
        {"title": "Circulating Supply", "value": st.get("circulating_supply"), "value_fmt": st.get("circulating_supply_fmt"), "display": st.get("circulating_supply_fmt")},
        {"title": "Unlocked Supply", "value": st.get("unlocked_total"), "value_fmt": st.get("unlocked_total_fmt"), "percentage": st.get("unlocked_pct"), "display": st.get("unlocked_total_fmt")},
        {"title": "Locked Supply", "value": st.get("locked_total"), "value_fmt": st.get("locked_total_fmt"), "percentage": st.get("locked_pct"), "display": st.get("locked_total_fmt")},
    ]
    if uninfo.get("show_info_button"):
        supply_cards.append({"title": "Unclassified Supply", "value": st.get("unclassified_total"), "value_fmt": st.get("unclassified_total_fmt"), "percentage": st.get("unclassified_pct"), "display": st.get("unclassified_total_fmt"), "show_info_button": True, "info": uninfo})
    else:
        supply_cards.append({"title": "Unclassified Supply", "value": st.get("unclassified_total"), "value_fmt": st.get("unclassified_total_fmt"), "percentage": st.get("unclassified_pct"), "display": st.get("unclassified_total_fmt"), "show_info_button": False})
    result = {
        "schema_version": "clean_frontend_v3_fixed_supply",
        "token": token,
        "live_market_data": mkt,
        "market_data": {
            "coingecko_id": cg_id,
            "live_price": live_price,
            "live_price_fmt": price_fmt(live_price),
            "price": live_price,
            "price_fmt": price_fmt(live_price),
            "live_market_cap": n(mkt.get("market_cap_raw")),
            "live_market_cap_fmt": mkt.get("market_cap"),
            "price_cache_ttl_seconds": PRICE_TTL,
            "circulating_supply": st.get("circulating_supply"),
            "total_supply": st.get("total_supply"),
            "max_supply": st.get("max_supply"),
        },
        "global_metrics": {
            **st,
            "unlocked_value_usd": n(st.get("unlocked_total")) * live_price,
            "unlocked_value_usd_fmt": usd(n(st.get("unlocked_total")) * live_price),
            "locked_value_usd": n(st.get("locked_total")) * live_price,
            "locked_value_usd_fmt": usd(n(st.get("locked_total")) * live_price),
            "unclassified_value_usd": n(st.get("unclassified_total")) * live_price,
            "unclassified_value_usd_fmt": usd(n(st.get("unclassified_total")) * live_price),
            "live_price_used": live_price,
            "live_price_used_fmt": price_fmt(live_price),
        },
        "supply_status": st,
        "unclassified_info": uninfo,
        "tge": tge_section,
        "tge_section": tge_section,
        "allocations": allocs,
        "unlock_by_allocation": allocs,
        "pie_chart_breakdown": pie,
        "past_events": past,
        "today_events": today_rows,
        "future_events": future,
        "all_events": all_events,
        "events_summary": {
            "today": today_date().isoformat(),
            "past_events_count": len(past),
            "today_events_count": len(today_rows),
            "future_events_count": len(future),
            "all_events_count": len(all_events),
            "today_tokens_total": total_tokens(today_rows),
            "today_tokens_total_fmt": tok(total_tokens(today_rows), symbol),
            "today_tokens_total_usd": total_usd_value(today_rows),
            "today_tokens_total_usd_fmt": usd(total_usd_value(today_rows)),
            "future_tokens_total": total_tokens(future),
            "future_tokens_total_fmt": tok(total_tokens(future), symbol),
            "future_tokens_total_usd": total_usd_value(future),
            "future_tokens_total_usd_fmt": usd(total_usd_value(future)),
            "all_event_tokens_total": total_tokens(all_events),
            "all_event_tokens_total_fmt": tok(total_tokens(all_events), symbol),
            "all_event_tokens_total_usd": total_usd_value(all_events),
            "all_event_tokens_total_usd_fmt": usd(total_usd_value(all_events)),
            "next_unlock": next_unlock,
            "live_price_used": live_price,
            "live_price_used_fmt": price_fmt(live_price),
            "price_cache_ttl_seconds": PRICE_TTL,
            "usd_formula": "past uses historical event-date price; today/future uses live token price",
        },
        "next_unlock": next_unlock,
        "app_views": {
            "supply_breakdown": {"cards": supply_cards, "pie": pie},
            "tge_section": tge_section,
            "token_card": None,
        },
        "live_value_rules": {
            "price_cache_ttl_seconds": PRICE_TTL,
            "future_unlock_usd_formula": "future unlock tokens * live token price",
            "today_unlock_usd_formula": "today unlock tokens * live token price",
            "past_unlock_usd_formula": "past unlock tokens * historical event-date price from master/manual data; if missing, USD is N/A",
            "refresh_behavior": "Today/future values update after cache TTL or refresh. Past historical values do not use live price.",
        },
        "data_quality": {
            "global_warning_removed": True,
            "max_supply_rule": "CoinGecko max_supply first, then manual max_supply, then total_supply, then circulating_supply fallback.",
            "unclassified_info_rule": "Info button is true only when unclassified_total is greater than zero.",
            "coingecko_only_supply_rule": "For tokens without manual schedule, circulating supply is shown as unlocked and max/total minus circulating is shown as locked.",
            "tge_section_rule": "Coin detail page can render app_views.tge_section. It includes TGE date, unlocked at TGE, locked after TGE, TGE USD value, allocation rows, and same-date TGE events.",
        },
    }
    result["app_views"]["token_card"] = light_row_from_detail(result)
    cache_set(DETAIL_CACHE, cache_key, {"ts": now, "data": copy.deepcopy(result)})
    return result


def light_row_from_detail(d: Dict[str, Any]) -> Dict[str, Any]:
    token = d.get("token", {})
    mkt = d.get("live_market_data", {})
    st = d.get("supply_status", {})
    uninfo = d.get("unclassified_info", {})
    nxt = d.get("next_unlock") or {}
    symbol = token.get("symbol") or mkt.get("symbol") or ""
    return {
        "identifier": token.get("id"),
        "id": token.get("id"),
        "slug": token.get("slug") or token.get("id"),
        "symbol": symbol,
        "name": token.get("name"),
        "logo": token.get("logo") or token.get("image"),
        "image": token.get("logo") or token.get("image"),
        "coingecko_id": token.get("coingecko_id") or token.get("id"),
        "rank": token.get("rank"),
        "price": mkt.get("price"),
        "price_raw": mkt.get("price_raw"),
        "market_cap": mkt.get("market_cap"),
        "market_cap_raw": mkt.get("market_cap_raw"),
        "fdv": mkt.get("fdv"),
        "fdv_raw": mkt.get("fdv_raw"),
        "volume_24h": mkt.get("volume_24h"),
        "volume_24h_raw": mkt.get("volume_24h_raw"),
        "change_24h": mkt.get("change_24h"),
        "change_7d": mkt.get("change_7d"),
        "change_30d": mkt.get("change_30d"),
        "sparkline_7d": mkt.get("sparkline_7d") or [],
        "circulating_supply": st.get("circulating_supply_fmt") or tok(st.get("circulating_supply"), symbol),
        "circulating_supply_raw": st.get("circulating_supply"),
        "total_supply": st.get("total_supply_fmt") or tok(st.get("total_supply"), symbol),
        "total_supply_raw": st.get("total_supply"),
        "max_supply": st.get("max_supply_fmt") or tok(st.get("max_supply"), symbol),
        "max_supply_raw": st.get("max_supply"),
        "has_unlock_data": token.get("has_unlock_data", False),
        "has_supply_mechanism": token.get("has_supply_mechanism", False),
        "data_source_internal": token.get("data_source_internal"),
        "unlocked_total": st.get("unlocked_total"),
        "unlocked_total_fmt": st.get("unlocked_total_fmt"),
        "unlocked_pct": st.get("unlocked_pct"),
        "locked_total": st.get("locked_total"),
        "locked_total_fmt": st.get("locked_total_fmt"),
        "locked_pct": st.get("locked_pct"),
        "unclassified_total": st.get("unclassified_total"),
        "unclassified_total_fmt": st.get("unclassified_total_fmt"),
        "unclassified_pct": st.get("unclassified_pct"),
        "has_unclassified": bool(uninfo.get("show_info_button")),
        "show_unclassified_info_button": bool(uninfo.get("show_info_button")),
        "next_unlock_date": nxt.get("date"),
        "next_unlock_amount": nxt.get("total_tokens_fmt") or nxt.get("amount_fmt"),
        "next_unlock_usd": nxt.get("total_usd_fmt") or nxt.get("unlock_day_dollar_value_fmt"),
    }


def preview_from_raw(raw: Dict[str, Any], mkt: Dict[str, Any], source: str) -> Dict[str, Any]:
    m = token_meta(raw)
    symbol = s(mkt.get("symbol") or m.get("symbol")).upper()
    price = n(mkt.get("price_raw"))
    rough = build_supply_status(raw, mkt, [], symbol)
    allocs = normalize_allocations(raw, symbol, price, n(rough.get("max_supply")) or n(rough.get("allocated_total")))
    if not allocs:
        allocs = coingecko_default_allocations(mkt, symbol, price)
    st = build_supply_status(raw, mkt, allocs, symbol)
    token = {
        "id": mkt.get("id") or m.get("coingecko_id"),
        "symbol": symbol,
        "name": mkt.get("name") or m.get("name"),
        "coingecko_id": mkt.get("id") or m.get("coingecko_id"),
        "logo": mkt.get("image") or m.get("logo") or "",
        "rank": mkt.get("rank") or m.get("rank"),
    }
    nxt = quick_next_unlock(raw, symbol, price, token)
    has_unclassified = n(st.get("unclassified_total")) > 0
    return {
        "data_source_internal": source,
        "has_unlock_data": True,
        "has_supply_mechanism": bool(find_mechanism(mkt.get("id") or m.get("coingecko_id"), m)),
        "unlocked_total": st.get("unlocked_total"),
        "unlocked_total_fmt": st.get("unlocked_total_fmt"),
        "unlocked_pct": st.get("unlocked_pct"),
        "locked_total": st.get("locked_total"),
        "locked_total_fmt": st.get("locked_total_fmt"),
        "locked_pct": st.get("locked_pct"),
        "unclassified_total": st.get("unclassified_total"),
        "unclassified_total_fmt": st.get("unclassified_total_fmt"),
        "unclassified_pct": st.get("unclassified_pct"),
        "has_unclassified": has_unclassified,
        "show_unclassified_info_button": has_unclassified,
        "next_unlock_date": nxt.get("date"),
        "next_unlock_amount": nxt.get("total_tokens_fmt"),
        "next_unlock_usd": nxt.get("total_usd_fmt") or nxt.get("unlock_day_dollar_value_fmt"),
    }


def coingecko_preview(mkt: Dict[str, Any]) -> Dict[str, Any]:
    symbol = s(mkt.get("symbol")).upper()
    price = n(mkt.get("price_raw"))
    raw = {"token": {"id": mkt.get("id"), "symbol": symbol, "name": mkt.get("name"), "coingecko_id": mkt.get("id")}}
    allocs = coingecko_default_allocations(mkt, symbol, price)
    st = build_supply_status(raw, mkt, allocs, symbol)
    return {
        "data_source_internal": "coingecko_only",
        "has_unlock_data": False,
        "has_supply_mechanism": False,
        "unlocked_total": st.get("unlocked_total"),
        "unlocked_total_fmt": st.get("unlocked_total_fmt"),
        "unlocked_pct": st.get("unlocked_pct"),
        "locked_total": st.get("locked_total"),
        "locked_total_fmt": st.get("locked_total_fmt"),
        "locked_pct": st.get("locked_pct"),
        "unclassified_total": 0.0,
        "unclassified_total_fmt": tok(0, symbol),
        "unclassified_pct": 0.0,
        "has_unclassified": False,
        "show_unclassified_info_button": False,
        "next_unlock_date": None,
        "next_unlock_amount": None,
        "next_unlock_usd": None,
    }



def light_row_from_market(mkt: Dict[str, Any]) -> Dict[str, Any]:
    """Ultra-light token row for dashboard/search/list pages.

    Speed rule:
    - do NOT scan manual/master unlock data here,
    - do NOT calculate locked/unlocked supply here,
    - do NOT include sparkline arrays here,
    - only return identity, logo, price, rank and basic market fields already present in cache.

    Full unlock/supply data is loaded only when a token detail, token events,
    allocations, supply, or calendar endpoint is opened.
    """
    symbol = s(mkt.get("symbol")).upper()
    cg_id = key(mkt.get("id") or mkt.get("coingecko_id") or symbol or mkt.get("name"))
    price_raw = n(mkt.get("price_raw"))

    return {
        "identifier": cg_id,
        "id": cg_id,
        "slug": cg_id,
        "symbol": symbol,
        "name": mkt.get("name"),
        "logo": mkt.get("image") or mkt.get("logo"),
        "image": mkt.get("image") or mkt.get("logo"),
        "coingecko_id": cg_id,
        "cmc_id": mkt.get("cmc_id"),
        "cmc_slug": mkt.get("cmc_slug"),
        "contract_address": mkt.get("contract_address"),
        "market_data_provider": mkt.get("market_data_provider") or mkt.get("source"),
        "rank": mkt.get("rank"),
        "price": mkt.get("price") or price_fmt(price_raw),
        "price_raw": price_raw,
        "market_cap": mkt.get("market_cap"),
        "market_cap_raw": mkt.get("market_cap_raw"),
        "fdv": mkt.get("fdv"),
        "fdv_raw": mkt.get("fdv_raw"),
        "volume_24h": mkt.get("volume_24h"),
        "volume_24h_raw": mkt.get("volume_24h_raw"),
        "change_24h": mkt.get("change_24h"),
        "change_7d": mkt.get("change_7d"),
        "change_30d": mkt.get("change_30d"),
        "sparkline_7d": [],

        # Compatibility fields for the existing Flutter cards.
        # They intentionally stay empty/zero on list pages for speed.
        "circulating_supply": "Not loaded",
        "circulating_supply_raw": None,
        "total_supply": "Not loaded",
        "total_supply_raw": None,
        "max_supply": "Not loaded",
        "max_supply_raw": None,
        "max_supply_available": False,
        "data_source_internal": ("cmc_top1000_light" if is_cmc_market_row(mkt) else "coingecko_top1000_light"),
        "has_unlock_data": False,
        "has_supply_mechanism": False,
        "unlocked_total": None,
        "unlocked_total_fmt": "Open detail",
        "unlocked_pct": 0.0,
        "locked_total": None,
        "locked_total_fmt": "Open detail",
        "locked_pct": 0.0,
        "unclassified_total": 0.0,
        "unclassified_total_fmt": "0",
        "unclassified_pct": 0.0,
        "has_unclassified": False,
        "show_unclassified_info_button": False,
        "next_unlock_date": None,
        "next_unlock_amount": None,
        "next_unlock_usd": None,
        "row_mode": "ultra_light_top1000_only",
    }

def build_app_rows(limit: int = APP_TOKEN_LIMIT) -> Dict[str, Any]:
    rows = [light_row_from_market(m) for m in fetch_top_markets(limit, sparkline=True)]
    return {
        "ok": True,
        "source": "cmc_top1000_with_manual_master_mechanism_overlay",
        "target_limit": limit,
        "total": len(rows),
        "count": len(rows),
        "tokens_with_unlock_data": sum(1 for r in rows if r.get("has_unlock_data")),
        "tokens_with_unclassified_supply": sum(1 for r in rows if r.get("has_unclassified")),
        "price_cache_ttl_seconds": PRICE_TTL,
        "note": "CMC is the only source for app top-1000 ranking. CoinGecko is chart-only. Manual tokenomics, MASTER_BACKUP, and supply mechanism are loaded only on detail/calendar endpoints.",
        "tokens": rows,
        "items": rows,
    }


# ============================================================
# DASHBOARD / CALENDAR
# ============================================================


def cached_top_market_rows(limit: int = APP_TOKEN_LIMIT, allow_network: bool = False, sparkline: bool = False) -> List[Dict[str, Any]]:
    """Fast non-blocking market rows.

    If cache is incomplete, return what exists for fast UI. If allow_network=True,
    fill the full requested limit instead of staying stuck at 200 rows.
    """
    limit = max(1, min(int(limit), APP_TOKEN_LIMIT))
    rows = cache_get(TOP_MARKETS_CACHE, "rows") or []

    if rows and len(rows) >= limit:
        return rows[:limit]

    if allow_network:
        fetched = fetch_top_markets(limit, sparkline=False, force=(len(rows) < limit))
        if fetched:
            return fetched[:limit]

    return rows[:limit]

def live_price_map(allow_network: bool = False) -> Dict[str, Dict[str, Any]]:
    now = time.time()
    if not allow_network and now - _PRICE_MAP_CACHE.get("ts", 0.0) < PRICE_MAP_TTL:
        data = _PRICE_MAP_CACHE.get("data")
        if isinstance(data, dict) and data:
            return data

    out: Dict[str, Dict[str, Any]] = {}

    # Use cached top-1000 rows only by default.
    for r in cached_top_market_rows(APP_TOKEN_LIMIT, allow_network=allow_network, sparkline=False):
        for x in [r.get("id"), r.get("coingecko_id"), r.get("symbol"), r.get("name")]:
            k = key(x)
            if k:
                out[k] = r

    # Include any individually refreshed /tokens/{identifier} market rows.
    for cg_id, payload in cache_items(MARKET_CACHE):
        if isinstance(payload, dict) and isinstance(payload.get("data"), dict):
            r = payload["data"]
            for x in [cg_id, r.get("id"), r.get("coingecko_id"), r.get("symbol"), r.get("name")]:
                k = key(x)
                if k:
                    out[k] = r

    if not allow_network:
        _PRICE_MAP_CACHE.update({"ts": now, "data": out})
    return out


def raw_has_event_data(raw: Dict[str, Any]) -> bool:
    if not isinstance(raw, dict):
        return False

    event_keys = [
        "all_events", "events", "unlock_events", "vesting_events", "token_unlocks",
        "unlock_schedule", "schedule", "past_events", "today_events", "future_events",
        "past_unlocks", "today_unlocks", "future_unlocks",
    ]

    for k in event_keys:
        if isinstance(raw.get(k), list) and raw.get(k):
            return True

    if isinstance(raw.get("next_unlock"), dict) and raw.get("next_unlock"):
        return True

    for parent_key in ["app_views", "raw_master_data"]:
        parent = raw.get(parent_key)
        if isinstance(parent, dict):
            for k in event_keys:
                if isinstance(parent.get(k), list) and parent.get(k):
                    return True
            if isinstance(parent.get("next_unlock"), dict) and parent.get("next_unlock"):
                return True

    return False


# ============================================================
# SHORT-LIVED ENDPOINT CACHE + UNLOCK RECORD MATCHING
# ============================================================

def endpoint_cache_get(cache_key: str, ttl: int = UNLOCK_ENDPOINT_TTL) -> Optional[Dict[str, Any]]:
    now = time.time()
    with ENDPOINT_CACHE_LOCK:
        cached = ENDPOINT_CACHE.get(cache_key)
        if isinstance(cached, dict) and now - n(cached.get("ts"), 0.0) < ttl:
            payload = copy.deepcopy(cached.get("data"))
            if isinstance(payload, dict):
                payload["cache_hit"] = True
                payload["cache_ttl_seconds"] = ttl
                payload["cache_age_seconds"] = round(now - n(cached.get("ts"), 0.0), 3)
            return payload
    return None


def endpoint_cache_put(cache_key: str, payload: Dict[str, Any]) -> Dict[str, Any]:
    with ENDPOINT_CACHE_LOCK:
        ENDPOINT_CACHE[cache_key] = {"ts": time.time(), "data": copy.deepcopy(payload)}
    payload["cache_hit"] = False
    payload["cache_ttl_seconds"] = UNLOCK_ENDPOINT_TTL
    return payload


def unlock_cache_signature() -> str:
    return ":".join([
        str(len(MANUAL)),
        str(len(MASTER)),
        str(len(cache_get(TOP_MARKETS_CACHE, "rows") or [])),
        str(int(cache_get(TOP_MARKETS_CACHE, "ts") or 0)),
    ])


def unlock_record_indexes() -> Dict[str, Any]:
    """Build a small index of only records that actually contain unlock events.

    This avoids scanning MANUAL/MASTER for every top-1000 market row and also
    gives us a safe fallback for CMC/CoinGecko id mismatches such as WLD where
    the market slug can differ from the manual coingecko_id.
    """
    sig = unlock_cache_signature()
    cached = UNLOCK_RECORD_INDEX_CACHE.get("data")
    if UNLOCK_RECORD_INDEX_CACHE.get("signature") == sig and isinstance(cached, dict):
        return cached

    alias_index: Dict[str, Tuple[Dict[str, Any], str]] = {}
    symbol_index: Dict[str, List[Tuple[Dict[str, Any], str]]] = {}
    symbol_name_index: Dict[Tuple[str, str], Tuple[Dict[str, Any], str]] = {}

    for rec, source in records_for_events():
        raw = rec.get("data", {})
        meta = rec.get("meta", {}) or token_meta(raw)
        symbol = s(meta.get("symbol")).upper()
        name_key = key(meta.get("name"))

        for alias in aliases_from_meta(meta):
            alias_key = key(alias)
            if alias_key and alias_key not in alias_index:
                alias_index[alias_key] = (rec, source)
            alias_low = low(alias)
            if alias_low and alias_low not in alias_index:
                alias_index[alias_low] = (rec, source)

        if symbol:
            symbol_index.setdefault(symbol, []).append((rec, source))
            if name_key:
                symbol_name_index[(symbol, name_key)] = (rec, source)

    data = {"alias": alias_index, "symbol": symbol_index, "symbol_name": symbol_name_index}
    UNLOCK_RECORD_INDEX_CACHE.update({"signature": sig, "data": data})
    return data


def find_unlock_record_for_market(market_row: Dict[str, Any]) -> Tuple[Optional[Dict[str, Any]], str, str]:
    """Return the manual/master unlock record matching a market row.

    Matching order:
    1) exact aliases: internal id, CoinGecko id, CMC slug/id, contract, symbol, name;
    2) strict symbol+name pair;
    3) unique-symbol fallback only when exactly one unlock record has that symbol.

    The unique-symbol fallback fixes silent drops caused by identifier drift while
    still avoiding common symbol-collision mistakes.
    """
    if not isinstance(market_row, dict):
        return None, "coingecko_only", "none"

    idx = unlock_record_indexes()
    aliases = uniq([s(x) for x in [
        market_row.get("id"),
        market_row.get("coingecko_id"),
        market_row.get("cmc_slug"),
        market_row.get("cmc_id"),
        market_row.get("slug"),
        market_row.get("contract_address"),
        market_row.get("symbol"),
        market_row.get("name"),
    ] if s(x)])

    for alias in aliases:
        for alias_key in uniq([key(alias), low(alias)]):
            hit = idx.get("alias", {}).get(alias_key)
            if hit:
                candidate, source = hit
                if raw_has_event_data(candidate.get("data", {})) and manual_record_matches_market_row(candidate, market_row, alias):
                    return candidate, source, f"alias:{alias_key}"

    market_symbol = s(market_row.get("symbol")).upper()
    market_name = key(market_row.get("name"))
    if market_symbol and market_name:
        hit = idx.get("symbol_name", {}).get((market_symbol, market_name))
        if hit:
            candidate, source = hit
            if raw_has_event_data(candidate.get("data", {})):
                return candidate, source, "symbol+name"

    symbol_hits = idx.get("symbol", {}).get(market_symbol, []) if market_symbol else []
    # De-duplicate the same token appearing in manual and master by identity.
    unique_hits: List[Tuple[Dict[str, Any], str]] = []
    seen_ids = set()
    for rec, source in symbol_hits:
        meta = rec.get("meta", {}) or token_meta(rec.get("data", {}))
        ident = key(meta.get("coingecko_id") or meta.get("slug") or meta.get("id") or meta.get("name") or meta.get("symbol"))
        if ident and ident not in seen_ids:
            seen_ids.add(ident)
            unique_hits.append((rec, source))
    if len(unique_hits) == 1:
        rec, source = unique_hits[0]
        if raw_has_event_data(rec.get("data", {})):
            return rec, source, "unique-symbol-fallback"

    return None, "coingecko_only", "none"


def next_unlock_preview_from_record(rec: Dict[str, Any], market_row: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    raw = rec.get("data", {}) if isinstance(rec, dict) else {}
    meta = rec.get("meta", {}) or token_meta(raw)
    cg_id = key((market_row or {}).get("id") or meta.get("coingecko_id") or meta.get("slug") or meta.get("symbol") or meta.get("name"))
    symbol = s((market_row or {}).get("symbol") or meta.get("symbol")).upper()
    live_price = n((market_row or {}).get("price_raw"))
    token = {
        "id": cg_id,
        "slug": cg_id,
        "symbol": symbol,
        "name": (market_row or {}).get("name") or meta.get("name"),
        "coingecko_id": cg_id,
        "logo": (market_row or {}).get("image") or (market_row or {}).get("logo") or meta.get("logo") or "",
        "image": (market_row or {}).get("image") or (market_row or {}).get("logo") or meta.get("logo") or "",
        "rank": (market_row or {}).get("rank") or meta.get("rank"),
        "has_unlock_data": True,
    }

    today = today_date()
    end = today + timedelta(days=3650)
    events: List[Dict[str, Any]] = []
    for raw_event in event_source_list(raw):
        if not isinstance(raw_event, dict):
            continue
        ev = normalize_event_fast_for_window(raw_event, symbol, live_price, token, today, end, 3650)
        if ev:
            events.append(ev)
    events.sort(key=lambda e: (parse_date(e.get("date")) or date.max, -n(e.get("total_usd"))))
    next_event = events[0] if events else quick_next_unlock(raw, symbol, live_price, token)
    return {
        "unlock_event_count": len(event_source_list(raw)),
        "future_unlock_event_count": len(events),
        "next_unlock": next_event if next_event else None,
        "next_unlock_date": (next_event or {}).get("date"),
        "next_unlock_amount": (next_event or {}).get("total_tokens_fmt"),
        "next_unlock_usd": (next_event or {}).get("total_usd_fmt") or (next_event or {}).get("unlock_day_dollar_value_fmt"),
    }


def unique_tokens_from_events(events: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    seen = set()
    for e in events:
        tok_obj = e.get("token") if isinstance(e.get("token"), dict) else {}
        ident = key(tok_obj.get("id") or tok_obj.get("coingecko_id") or e.get("coingecko_id") or e.get("symbol") or e.get("name"))
        if ident and ident not in seen:
            seen.add(ident)
            out.append(tok_obj)
    return out


def records_for_events() -> List[Tuple[Dict[str, Any], str]]:
    rows = []
    seen = set()

    # Prefer manual corrected files over huge master backup duplicates.
    for table, source in [(MANUAL, "manual_corrected"), (MASTER, "master_backup")]:
        for rec in table.values():
            raw = rec.get("data", {})
            if not raw_has_event_data(raw):
                continue

            m = rec.get("meta", {}) or token_meta(raw)
            ids = identity_set(m)
            if seen.intersection(ids):
                continue

            seen.update(ids)
            rows.append((rec, source))

    return rows


def event_in_requested_window(e: Dict[str, Any], today: date, end: date, days: int) -> bool:
    d = parse_date(e.get("date") or e.get("unlock_date") or e.get("event_date"))
    if not d:
        return False
    if days == 0:
        return d == today
    return today <= d <= end


def normalize_event_fast_for_window(
    raw_event: Dict[str, Any],
    symbol: str,
    live_price: float,
    token: Dict[str, Any],
    today: date,
    end: date,
    days: int,
) -> Optional[Dict[str, Any]]:
    """
    Parse date first, normalize only events inside the requested window.
    This is much faster than normalizing all historical events for every token.
    """
    if not event_in_requested_window(raw_event, today, end, days):
        return None
    return normalize_event(raw_event, symbol, live_price, token)


def collect_events(days: int, limit: int = 10000, use_cache: bool = True) -> List[Dict[str, Any]]:
    days = max(0, min(int(days), 3650))
    limit = max(1, min(int(limit), 50000))
    cache_key = f"days={days}:limit={limit}:date={today_date().isoformat()}"
    now = time.time()

    cached_events = cache_get(EVENTS_CACHE, cache_key)
    if use_cache and isinstance(cached_events, dict) and now - n(cached_events.get("ts"), 0.0) < DASHBOARD_TTL:
        return cached_events.get("data")

    today = today_date()
    end = today + timedelta(days=days)
    markets = live_price_map(allow_network=False)
    rows: List[Dict[str, Any]] = []

    for rec, source in records_for_events():
        try:
            raw = rec.get("data", {})
            m = rec.get("meta", token_meta(raw))
            cg_id = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name"))
            symbol = s(m.get("symbol")).upper()

            mkt = (
                markets.get(cg_id)
                or markets.get(key(m.get("symbol")))
                or markets.get(key(m.get("name")))
                or fallback_market(raw, cg_id)
            )

            live_price = n(mkt.get("price_raw"))
            symbol = s(mkt.get("symbol") or symbol).upper()

            token = {
                "id": cg_id,
                "slug": cg_id,
                "symbol": symbol,
                "name": mkt.get("name") or m.get("name"),
                "coingecko_id": cg_id,
                "logo": mkt.get("image") or mkt.get("logo") or m.get("logo") or "",
                "image": mkt.get("image") or mkt.get("logo") or m.get("logo") or "",
                "rank": mkt.get("rank") or m.get("rank"),
            }

            for raw_event in event_source_list(raw):
                if not isinstance(raw_event, dict):
                    continue
                e = normalize_event_fast_for_window(raw_event, symbol, live_price, token, today, end, days)
                if e:
                    rows.append(e)
                    if len(rows) >= limit:
                        break

            if len(rows) >= limit:
                break

        except Exception:
            # Keep calendar/search alive even if one token file has malformed event data.
            continue

    rows.sort(key=lambda e: (s(e.get("date")), -n(e.get("total_usd"))))

    if use_cache:
        cache_set(EVENTS_CACHE, cache_key, {"ts": now, "data": rows})

    return rows


def build_app_rows(limit: int = APP_TOKEN_LIMIT, allow_network: bool = False) -> Dict[str, Any]:
    """Fast top-1000-only token list for app pages.

    This intentionally does not fall back to MASTER_BACKUP/manual rows, because
    those files can contain 12k+ records and caused the app to show counts like
    12,876. The app list/search now stays strictly inside CoinGecko top 1000.
    """
    limit = max(1, min(int(limit), APP_TOKEN_LIMIT))
    now = time.time()

    cached = APP_ROWS_CACHE.get("data")
    if cached and APP_ROWS_CACHE.get("limit", 0) >= limit and now - APP_ROWS_CACHE.get("ts", 0.0) < SEARCH_TTL:
        all_cached = cached.get("all_tokens") or cached.get("tokens") or []
        rows = all_cached[:limit]
        loaded_count = len(all_cached)
        cache_ready = len(cache_get(TOP_MARKETS_CACHE, "rows") or []) >= APP_TOKEN_LIMIT
        return {
            **cached,
            "tokens": rows,
            "items": rows,
            "count": len(rows),
            "page_count": len(rows),
            "total": APP_TOKEN_LIMIT,
            "total_count": APP_TOKEN_LIMIT,
            "loaded_total": loaded_count,
            "tokens_loaded_count": loaded_count,
            "target_total": APP_TOKEN_LIMIT,
            "tokens_target_count": APP_TOKEN_LIMIT,
            "is_full_cache_ready": cache_ready,
            "is_loading_full_1000": not cache_ready,
            "cache_hit": True,
        }

    if cache_get(TOP_MARKETS_CACHE, "rows") and not TOP_MARKETS_INDEX:
        rebuild_market_index()
    if cache_get(TOP_MARKETS_CACHE, "rows") and not LIGHT_ROW_INDEX:
        prebuild_light_rows(APP_TOKEN_LIMIT)

    markets = cached_top_market_rows(APP_TOKEN_LIMIT, allow_network=allow_network, sparkline=False)[:APP_TOKEN_LIMIT]
    rows: List[Dict[str, Any]] = []
    seen = set()

    for mkt in markets:
        try:
            row = light_row_from_market(mkt)
        except Exception:
            continue
        rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
        if rid and rid not in seen:
            seen.add(rid)
            rows.append(row)
        if len(rows) >= APP_TOKEN_LIMIT:
            break

    cache_ready = len(cache_get(TOP_MARKETS_CACHE, "rows") or []) >= APP_TOKEN_LIMIT
    data = {
        "ok": True,
        "source": "cmc_top1000_ultra_light_only",
        "target_limit": APP_TOKEN_LIMIT,
        "target_total": APP_TOKEN_LIMIT,
        "tokens_target_count": APP_TOKEN_LIMIT,
        "loaded_total": len(rows),
        "tokens_loaded_count": len(rows),
        "total": APP_TOKEN_LIMIT,
        "total_count": APP_TOKEN_LIMIT,
        "count": len(rows),
        "is_full_cache_ready": cache_ready,
        "is_loading_full_1000": not cache_ready,
        "cache_status": "ready" if cache_ready else "warming",
        "cache_hit": False,
        "network_allowed": allow_network,
        "top_market_cache_count": len(cache_get(TOP_MARKETS_CACHE, "rows") or []),
        "top_market_index_count": len(TOP_MARKETS_INDEX),
        "light_row_index_count": len(LIGHT_ROW_INDEX),
        "tokens_with_unlock_data": 0,
        "tokens_with_unclassified_supply": 0,
        "price_cache_ttl_seconds": PRICE_TTL,
        "search_cache_ttl_seconds": SEARCH_TTL,
        "refresh_state": REFRESH_STATE,
        "note": "CMC top-1000-only ultra-light rows. CoinGecko is chart-only and never used for app ranking.",
        "all_tokens": rows,
        "tokens": rows[:limit],
        "items": rows[:limit],
    }

    APP_ROWS_CACHE.update({"ts": now, "limit": APP_TOKEN_LIMIT, "data": data})
    return data

def manual_search_row(rec: Dict[str, Any], q: str = "") -> Optional[Dict[str, Any]]:
    raw = rec.get("data", {})
    m = rec.get("meta", token_meta(raw))
    ql = low(q)
    haystack = " ".join([s(m.get("name")), s(m.get("symbol")), s(m.get("slug")), s(m.get("coingecko_id")), s(m.get("id"))]).lower()
    if ql and ql not in haystack:
        return None

    markets = live_price_map(allow_network=False)
    cg_id = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name"))
    mkt = markets.get(cg_id) or markets.get(key(m.get("symbol"))) or markets.get(key(m.get("name"))) or fallback_market(raw, cg_id)

    # Fill basic market identity from manual meta when fallback data is empty.
    mkt["id"] = mkt.get("id") or cg_id
    mkt["coingecko_id"] = mkt.get("coingecko_id") or cg_id
    mkt["symbol"] = mkt.get("symbol") or s(m.get("symbol")).upper()
    mkt["name"] = mkt.get("name") or m.get("name")
    mkt["logo"] = mkt.get("logo") or m.get("logo") or ""
    mkt["image"] = mkt.get("image") or mkt.get("logo") or ""

    try:
        return light_row_from_market(mkt)
    except Exception:
        return {
            "identifier": cg_id,
            "id": cg_id,
            "slug": cg_id,
            "symbol": s(m.get("symbol")).upper(),
            "name": m.get("name"),
            "coingecko_id": cg_id,
            "logo": m.get("logo") or "",
            "image": m.get("logo") or "",
            "data_source_internal": rec.get("source", "manual_or_master"),
            "has_unlock_data": raw_has_event_data(raw),
            "price_cache_ttl_seconds": PRICE_TTL,
        }



def fast_search(q: str = "", limit: int = 50, use_cache: bool = True) -> List[Dict[str, Any]]:
    """Fast top-1000-only search.

    Manual/master backup rows are deliberately excluded from search results so
    the app never exposes 12k+ backup records as normal app tokens.
    """
    limit = max(1, min(int(limit), 200))
    ql = low(q)
    cache_key = f"top1000-only:q={ql}:limit={limit}:top={len(cache_get(TOP_MARKETS_CACHE, 'rows') or [])}:light={len(LIGHT_ROW_INDEX)}"
    now = time.time()

    cached_search = cache_get(SEARCH_CACHE, cache_key)
    if use_cache and isinstance(cached_search, dict) and now - n(cached_search.get("ts"), 0.0) < SEARCH_TTL:
        return cached_search.get("data")

    if cache_get(TOP_MARKETS_CACHE, "rows") and not LIGHT_ROW_INDEX:
        prebuild_light_rows(APP_TOKEN_LIMIT)

    rows: List[Dict[str, Any]] = []
    seen = set()
    source_rows = list(LIGHT_ROW_INDEX.values()) if LIGHT_ROW_INDEX else [light_row_from_market(m) for m in cached_top_market_rows(APP_TOKEN_LIMIT, allow_network=False, sparkline=False)]

    for row in source_rows[:APP_TOKEN_LIMIT]:
        text_blob = " ".join([s(row.get("name")), s(row.get("symbol")), s(row.get("id")), s(row.get("coingecko_id")), s(row.get("slug"))]).lower()
        if ql and ql not in text_blob:
            continue
        rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
        if rid and rid in seen:
            continue
        if rid:
            seen.add(rid)
        rows.append(row)
        if len(rows) >= limit:
            break

    cache_set(SEARCH_CACHE, cache_key, {"ts": now, "data": rows})
    return rows

def total_event_value(evs: List[Dict[str, Any]]) -> float:
    return sum(n(e.get("total_usd")) for e in evs)


def unlock_windows_data() -> Dict[str, Any]:
    """Reusable unlock windows for dashboard, calendar, market overview and app cards.

    Ultra-fast rule:
    - cache the full today/7D/30D window bundle,
    - scan 30D only once per DASHBOARD_TTL/date,
    - do not rebuild three windows repeatedly on every dashboard open.
    """
    now = time.time()
    today_key = today_date().isoformat()
    cached = UNLOCK_WINDOWS_CACHE.get("data")
    if cached and UNLOCK_WINDOWS_CACHE.get("date") == today_key and now - UNLOCK_WINDOWS_CACHE.get("ts", 0.0) < DASHBOARD_TTL:
        return cached

    thirty_all = collect_events(30, limit=50000)

    today_events = [e for e in thirty_all if e.get("is_today")]
    seven_events = [
        e for e in thirty_all
        if not e.get("is_past") and n(e.get("days_left"), 999999) <= 7
    ]
    thirty_events = [e for e in thirty_all if not e.get("is_past") and n(e.get("days_left"), 999999) <= 30]

    # Fallbacks: this fixes the case where /calendar or /today has events, but
    # /dashboard-lite previously showed zeros because the 30D cache was stale.
    if not today_events:
        direct_today = collect_events(0, limit=50000, use_cache=False)
        if direct_today:
            today_events = direct_today
    if not seven_events:
        direct_seven = collect_events(7, limit=50000, use_cache=False)
        if direct_seven:
            seven_events = direct_seven
    if not thirty_events:
        direct_thirty = collect_events(30, limit=50000, use_cache=False)
        if direct_thirty:
            thirty_events = direct_thirty

    today_events = sorted(today_events, key=lambda e: n(e.get("total_usd")), reverse=True)
    seven_events = sorted(seven_events, key=lambda e: n(e.get("total_usd")), reverse=True)
    thirty_events = sorted(thirty_events, key=lambda e: n(e.get("total_usd")), reverse=True)

    def unique_coin_count(evs: List[Dict[str, Any]]) -> int:
        ids = set()
        for e in evs:
            tok_obj = e.get("token") if isinstance(e.get("token"), dict) else {}
            k = key(tok_obj.get("id") or tok_obj.get("coingecko_id") or e.get("coingecko_id") or e.get("symbol") or e.get("name"))
            if k:
                ids.add(k)
        return len(ids)

    cache_ready = len(cache_get(TOP_MARKETS_CACHE, "rows") or []) >= APP_TOKEN_LIMIT
    loading = (not cache_ready) or bool(REFRESH_STATE.get("running"))

    def pack(days: int, evs: List[Dict[str, Any]]) -> Dict[str, Any]:
        return {
            "days": days,
            "count": len(evs),
            "event_count": len(evs),
            "coin_count": unique_coin_count(evs),
            "total_value_usd": total_event_value(evs),
            "total_value_usd_fmt": usd(total_event_value(evs)),
            "events": evs,
            "items": evs,
            "data_ready": True,
            "still_loading_prices": loading,
            "top_market_cache_count": len(cache_get(TOP_MARKETS_CACHE, "rows") or []),
            "tokens_target_count": APP_TOKEN_LIMIT,
        }

    result = {
        "today": pack(0, today_events),
        "seven_days": pack(7, seven_events),
        "thirty_days": pack(30, thirty_events),
    }
    UNLOCK_WINDOWS_CACHE.update({"ts": now, "date": today_key, "data": result})
    return result


def dashboard_data() -> Dict[str, Any]:
    """Ultra-fast dashboard data.

    Dashboard must not calculate today/7D/30D unlocks. Those are Calendar-only
    or explicit /unlocks-summary?compute=true tasks now.
    """
    now = time.time()
    if DASHBOARD_CACHE["data"] and now - DASHBOARD_CACHE["ts"] < DASHBOARD_TTL:
        return DASHBOARD_CACHE["data"]

    token_rows_data = build_app_rows(10, allow_network=False)
    token_rows = token_rows_data.get("tokens", [])[:10]
    token_rows = apply_cmc_quotes_to_coin_rows(token_rows)
    cache_count = len(cache_get(TOP_MARKETS_CACHE, "rows") or [])
    is_full_cache_ready = cache_count >= APP_TOKEN_LIMIT

    data = {
        "version": APP_VERSION,
        "fast_mode": True,
        "dashboard_mode": "coins_only_no_unlock_cards",
        "tokens_count": APP_TOKEN_LIMIT,
        "tokens_loaded_count": cache_count,
        "tokens_target_count": APP_TOKEN_LIMIT,
        "target_total": APP_TOKEN_LIMIT,
        "first_page_size": 10,
        "is_full_cache_ready": is_full_cache_ready,
        "is_loading_full_1000": not is_full_cache_ready,
        "cache_status": "ready" if is_full_cache_ready else "warming",
        "tokens_with_unlock_data": 0,
        "tokens_with_unclassified_supply": 0,
        "total_market_cap": 0,
        "total_market_cap_fmt": "$0.00",
        "today_unlock_count": 0,
        "today_unlock_value": 0,
        "today_unlock_value_fmt": "$0.00",
        "seven_day_unlock_count": 0,
        "seven_day_unlock_value": 0,
        "seven_day_unlock_value_fmt": "$0.00",
        "thirty_day_unlock_count": 0,
        "thirty_day_unlock_value": 0,
        "thirty_day_unlock_value_fmt": "$0.00",
        "total_future_unlock_count": 0,
        "total_future_unlock_value": 0,
        "total_future_unlock_value_fmt": "$0.00",
        "top_today_unlocks": [],
        "top_7d_unlocks": [],
        "top_30d_unlocks": [],
        "tokens_preview": token_rows,
        "price_cache_ttl_seconds": PRICE_TTL,
        "auto_price_refresh": AUTO_PRICE_REFRESH,
        "refresh_state": REFRESH_STATE,
        "search_cache_ttl_seconds": SEARCH_TTL,
        "cache_note": "Dashboard is coins-only and does not scan unlock windows.",
    }

    DASHBOARD_CACHE.update({"ts": now, "data": data})
    return data

@app.on_event("startup")
def startup() -> None:
    load_top_cache()
    load_all_files()
    rebuild_market_index()
    prebuild_light_rows(APP_TOKEN_LIMIT)

    print(f"Manual folder: {MANUAL_DIR}")
    print(f"Loaded manual={len(MANUAL)} master={len(MASTER)} mechanisms={len(MECH)}")
    print("Startup options:")
    print("  1) skip       = fastest start, use disk/manual cache only")
    print("  2) background = start API now, refresh top 1000 coins in background")
    print("  3) blocking   = refresh top 1000 before API is ready")
    print(f"Selected STARTUP_FETCH_MODE={STARTUP_FETCH_MODE}")

    if STARTUP_FETCH_MODE == "blocking":
        refresh_top_markets_background()
    elif STARTUP_FETCH_MODE == "background":
        threading.Thread(target=refresh_top_markets_background, daemon=True).start()

    if AUTO_PRICE_REFRESH:
        threading.Thread(target=auto_price_refresh_loop, daemon=True).start()

    print("Backend started in ULTRA FAST cache-first mode. Network refresh is manual/rate-limit-aware.")


# ============================================================
# ROUTES
# ============================================================

@app.get("/")
def root():
    return {
        "name": "Token Unlock Tracker Backend",
        "version": APP_VERSION,
        "status": "running",
        "manual_tokens_dir": str(MANUAL_DIR),
        "manual_json_files_found": len(scan_files()),
        "manual_token_count": len(MANUAL),
        "master_token_count": len(MASTER),
        "mechanism_token_count": len(MECH),
        "top_market_count": len(cache_get(TOP_MARKETS_CACHE, "rows", [])),
        "top_market_index_count": len(TOP_MARKETS_INDEX),
        "light_row_index_count": len(LIGHT_ROW_INDEX),
        "price_cache_ttl_seconds": PRICE_TTL,
        "refresh_state": REFRESH_STATE,
    }


@app.get("/health")
def health():
    return {
        "status": "ok",
        "version": APP_VERSION,
        "manual_tokens_dir": str(MANUAL_DIR),
        "manual_json_files_found": len(scan_files()),
        "manual_token_count": len(MANUAL),
        "master_token_count": len(MASTER),
        "mechanism_token_count": len(MECH),
        "top_market_count": len(cache_get(TOP_MARKETS_CACHE, "rows", [])),
        "top_market_index_count": len(TOP_MARKETS_INDEX),
        "light_row_index_count": len(LIGHT_ROW_INDEX),
        "loaded_files": LOADED_FILES,
        "load_errors": LOAD_ERRORS,
        "price_cache_ttl_seconds": PRICE_TTL,
        "refresh_state": REFRESH_STATE,
    }


@app.get("/startup-options")
def startup_options():
    return {
        "selected": STARTUP_FETCH_MODE,
        "options": [
            {
                "id": "skip",
                "title": "Fast start / Skip CoinGecko fetch",
                "description": "Use disk cache plus manual/master data only. Best for fastest app opening.",
                "env": "STARTUP_FETCH_MODE=skip",
            },
            {
                "id": "background",
                "title": "Background refresh top 1000",
                "description": "Start API immediately and fetch top 1000 coins in the background.",
                "env": "STARTUP_FETCH_MODE=background",
            },
            {
                "id": "blocking",
                "title": "Full refresh before ready",
                "description": "Fetch top 1000 coins first, then open API. Slower startup but freshest list.",
                "env": "STARTUP_FETCH_MODE=blocking",
            },
        ],
        "recommended_for_app_speed": "background",
        "skip_available": True,
        "refresh_state": REFRESH_STATE,
    }


@app.post("/refresh")
def refresh_post(background_tasks: BackgroundTasks):
    load_all_files()
    cache_clear(MARKET_CACHE)
    cache_clear(CHART_CACHE)
    cache_clear(DETAIL_CACHE)
    cache_clear(EVENTS_CACHE)
    cache_clear(SEARCH_CACHE)
    ENDPOINT_CACHE.clear()
    UNLOCK_RECORD_INDEX_CACHE.update({"signature": None, "data": None})
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
    clear_fast_indexes(clear_market_index=False)
    rebuild_market_index()
    prebuild_light_rows(APP_TOKEN_LIMIT)
    background_tasks.add_task(refresh_top_markets_background)
    return {
        **health(),
        "refresh_note": "Manual files reloaded. Indexes rebuilt now. CoinGecko refresh is cache-first/rate-limit-safe and may skip network if cache is fresh.",
    }


@app.get("/refresh")
def refresh(background_tasks: BackgroundTasks):
    return refresh_post(background_tasks)


@app.get("/refresh/prices")
def refresh_prices(
    background_tasks: BackgroundTasks,
    wait: bool = Query(False),
    force: bool = Query(False),
):
    """Rate-limit-safe price refresh.

    Flutter can call this every 3 minutes. It returns immediately when cache is
    still fresh, so the app does not freeze and CoinGecko does not get hammered.
    Use force=true only when you really want a fresh top-1000 fetch.
    """
    now = time.time()
    rows = cache_get(TOP_MARKETS_CACHE, "rows") or []
    cache_age = now - float(cache_get(TOP_MARKETS_CACHE, "ts") or 0.0)
    if not force and rows and cache_age < TOP_TTL:
        return {
            "ok": True,
            "message": "Using cached prices. Network refresh skipped because cache is still fresh.",
            "network_skipped": True,
            "cache_age_seconds": round(cache_age, 2),
            "top_market_count": len(rows),
            "price_cache_ttl_seconds": PRICE_TTL,
            "top_cache_ttl_seconds": TOP_TTL,
            "refresh_state": REFRESH_STATE,
        }
    if wait:
        refresh_top_markets_background(force=force)
    else:
        background_tasks.add_task(refresh_top_markets_background, force)
    return {
        "ok": True,
        "message": "Price refresh queued" if not wait else "Price refresh finished",
        "network_skipped": False,
        "price_cache_ttl_seconds": PRICE_TTL,
        "top_cache_ttl_seconds": TOP_TTL,
        "top_market_count": len(rows),
        "refresh_state": REFRESH_STATE,
    }


@app.get("/refresh/status")
def refresh_status():
    return REFRESH_STATE

@app.get("/debug/date")
def debug_date():
    return {"today": today_date().isoformat(), "app_today_override": APP_TODAY_OVERRIDE or None, "system_date": date.today().isoformat()}


@app.get("/debug-data")
def debug_data():
    files = scan_files()
    return {
        "base_dir": str(BASE_DIR),
        "manual_dir": str(MANUAL_DIR),
        "manual_dir_exists": MANUAL_DIR.exists(),
        "json_files_found": len(files),
        "first_50_files": [p.name for p in files[:50]],
        "loaded_manual_count": len(MANUAL),
        "loaded_master_count": len(MASTER),
        "loaded_mechanism_count": len(MECH),
        "top_market_cache_count": len(cache_get(TOP_MARKETS_CACHE, "rows") or []),
        "loaded_files": LOADED_FILES,
        "load_errors": LOAD_ERRORS,
        "today": today_date().isoformat(),
        "note": "MASTER_BACKUP.json can be in manual_tokens or the app root; this backend scans both.",
    }


@app.get("/debug-today-source")
def debug_today_source():
    today_key = today_date().isoformat()

    def count_table(table: Dict[str, Dict[str, Any]]) -> Dict[str, Any]:
        token_matches = 0
        event_matches = 0
        examples = []
        for rec in table.values():
            raw = rec.get("data", {})
            matched = []
            for ev in event_source_list(raw):
                d = parse_date(ev.get("date") or ev.get("unlock_date") or ev.get("event_date"))
                if d and d.isoformat() == today_key:
                    matched.append(ev)
            if matched:
                token_matches += 1
                event_matches += len(matched)
                if len(examples) < 10:
                    m = rec.get("meta", token_meta(raw))
                    examples.append({"name": m.get("name"), "symbol": m.get("symbol"), "events": len(matched), "file": rec.get("file")})
        return {"tokens_with_today_events": token_matches, "today_event_count": event_matches, "examples": examples}

    return {
        "today": today_key,
        "manual": count_table(MANUAL),
        "master": count_table(MASTER),
        "mechanisms": count_table(MECH),
        "combined_after_dedup": {
            "today_event_count": len(collect_events(0, limit=50000, use_cache=False)),
            "seven_day_event_count": len(collect_events(7, limit=50000, use_cache=False)),
            "thirty_day_event_count": len(collect_events(30, limit=50000, use_cache=False)),
        },
    }



@app.get("/tokens")
def tokens(
    background_tasks: BackgroundTasks,
    limit: int = Query(APP_TOKEN_LIMIT, ge=1, le=APP_TOKEN_LIMIT),
    page: int = Query(1, ge=1),
    page_size: int = Query(PAGE_DEFAULT_SIZE, ge=1, le=250),
    source: str = Query("app1000"),
    fast: bool = Query(True),
    refresh: bool = Query(False),
):
    """Ultra-fast paginated top-1000-only token list.

    Even if the Flutter app asks for 50 rows, the backend returns max 10 rows
    per page to keep first paint and scrolling very fast.
    """
    if source not in {"app1000", "coingecko", "top1000"}:
        raise HTTPException(status_code=400, detail="Use source=app1000")

    limit = min(int(limit), APP_TOKEN_LIMIT)
    effective_page_size = max(1, min(int(page_size), 10))
    cached_rows = cache_get(TOP_MARKETS_CACHE, "rows") or []

    start = (page - 1) * effective_page_size
    end = start + effective_page_size
    lazy_limit = max(effective_page_size, min(end, limit, APP_TOKEN_LIMIT))

    if refresh or len(cached_rows) < lazy_limit:
        background_tasks.add_task(refresh_top_markets_background)

    all_rows_data = build_app_rows(lazy_limit, allow_network=False)
    all_rows = (all_rows_data.get("all_tokens") or all_rows_data.get("tokens") or [])[:APP_TOKEN_LIMIT]
    page_rows = all_rows[start:end]

    target_total = APP_TOKEN_LIMIT
    total_pages = max(1, math.ceil(target_total / effective_page_size))
    has_next = end < target_total
    has_previous = page > 1
    cache_ready = len(cached_rows) >= APP_TOKEN_LIMIT

    return {
        **all_rows_data,
        "tokens": page_rows,
        "items": page_rows,
        "count": len(page_rows),
        "page_count": len(page_rows),
        "total": target_total,
        "total_count": target_total,
        "target_total": target_total,
        "tokens_target_count": target_total,
        "loaded_total": len(all_rows),
        "tokens_loaded_count": len(all_rows),
        "is_full_cache_ready": cache_ready,
        "is_loading_full_1000": not cache_ready,
        "cache_status": "ready" if cache_ready else "warming",
        "page": page,
        "page_size": effective_page_size,
        "requested_page_size": page_size,
        "max_page_size_enforced": 10,
        "total_pages": total_pages,
        "has_next": has_next,
        "has_previous": has_previous,
        "next_page": page + 1 if has_next else None,
        "previous_page": page - 1 if has_previous else None,
        "page_button": {
            "enabled": has_next,
            "label": "Load More",
            "next_page": page + 1 if has_next else None,
            "endpoint": f"/tokens?page={page + 1}&page_size={effective_page_size}&limit={target_total}&source=app1000&fast=true",
        },
        "pagination_note": "Top-1000 only. Max 10 coins per page. Unlock/supply fields load only on detail/calendar endpoints.",
    }


@app.get("/dashboard")
def dashboard():
    return dashboard_data()



@app.get("/dashboard-lite")
def dashboard_lite():
    """Instant dashboard endpoint for app first paint.

    No today/7D/30D unlock cards and no unlock scans. The first dashboard should
    show only the coin list loaded from /tokens?page=1.
    """
    top_rows = cache_get(TOP_MARKETS_CACHE, "rows") or []
    cache_count = len(top_rows)
    is_full_cache_ready = cache_count >= APP_TOKEN_LIMIT

    return {
        "version": APP_VERSION,
        "lite": True,
        "instant": True,
        "dashboard_mode": "coins_only_no_unlock_cards",
        "tokens_count": APP_TOKEN_LIMIT,
        "tokens_loaded_count": cache_count,
        "tokens_target_count": APP_TOKEN_LIMIT,
        "target_total": APP_TOKEN_LIMIT,
        "first_page_size": 10,
        "is_full_cache_ready": is_full_cache_ready,
        "is_loading_full_1000": not is_full_cache_ready,
        "cache_status": "ready" if is_full_cache_ready else "warming",
        "tokens_with_unlock_data": 0,
        "tokens_with_unclassified_supply": 0,
        "total_market_cap": 0,
        "total_market_cap_fmt": "$0.00",
        "today_unlock_count": 0,
        "today_unlock_event_count": 0,
        "today_unlock_coin_count": 0,
        "today_unlock_value": 0,
        "today_unlock_value_fmt": "$0.00",
        "seven_day_unlock_count": 0,
        "seven_day_unlock_event_count": 0,
        "seven_day_unlock_coin_count": 0,
        "seven_day_unlock_value": 0,
        "seven_day_unlock_value_fmt": "$0.00",
        "thirty_day_unlock_count": 0,
        "thirty_day_unlock_event_count": 0,
        "thirty_day_unlock_coin_count": 0,
        "thirty_day_unlock_value": 0,
        "thirty_day_unlock_value_fmt": "$0.00",
        "total_future_unlock_count": 0,
        "total_future_unlock_value": 0,
        "total_future_unlock_value_fmt": "$0.00",
        "top_today_unlocks": [],
        "top_7d_unlocks": [],
        "top_30d_unlocks": [],
        "today_data_ready": False,
        "seven_day_data_ready": False,
        "thirty_day_data_ready": False,
        "still_loading_prices": bool(REFRESH_STATE.get("running")),
        "price_cache_ttl_seconds": PRICE_TTL,
        "auto_price_refresh": AUTO_PRICE_REFRESH,
        "refresh_state": REFRESH_STATE,
        "note": "Dashboard first paint is coins-only. Use /calendar or /unlocks-summary?compute=true for unlock windows.",
    }


@app.get("/stats")
def stats():
    d = dashboard_data()
    return {
        "ok": True,
        "version": APP_VERSION,
        "manual_token_count": len(MANUAL),
        "master_token_count": len(MASTER),
        "mechanism_token_count": len(MECH),
        **d,
    }


@app.get("/status")
def status():
    return health()


@app.get("/market-overview")
def market_overview():
    d = dashboard_data()
    keys = [
        "tokens_count",
        "tokens_with_unlock_data",
        "tokens_with_unclassified_supply",
        "total_market_cap",
        "total_market_cap_fmt",
        "today_unlock_value",
        "today_unlock_value_fmt",
        "seven_day_unlock_value",
        "seven_day_unlock_value_fmt",
        "thirty_day_unlock_value",
        "thirty_day_unlock_value_fmt",
        "total_future_unlock_value",
        "total_future_unlock_value_fmt",
        "price_cache_ttl_seconds",
    ]
    return {k: d.get(k) for k in keys}


@app.get("/search")
def search(q: str = "", limit: int = Query(50, ge=1, le=200)):
    rows = fast_search(q, limit)
    return {
        "query": q,
        "total": len(rows),
        "count": len(rows),
        "tokens": rows,
        "items": rows,
        "price_cache_ttl_seconds": PRICE_TTL,
        "note": "Fast search uses cached top-1000 rows plus manual/master token files. It does not wait for CoinGecko.",
    }


@app.get("/tokens/{identifier}/header")
def token_header(identifier: str, refresh: bool = Query(False), force: bool = Query(False)):
    """Stage 1 detail page endpoint: instant header/price/supply numbers from cache.

    Use ?refresh=true every 3 minutes from Flutter to force a fresh single-coin price.
    """
    mkt = refresh_single_market(identifier) if (refresh or force) else top_market_by_identifier(identifier)
    if not mkt:
        mkt = live_cmc_token_lookup(identifier, force=bool(refresh or force))

    if not mkt:
        rec, _source = find_manual_master(identifier)
        if rec:
            raw = rec.get("data", {})
            m = rec.get("meta", token_meta(raw))
            cg_id = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name") or identifier)
            mkt = fallback_market(raw, cg_id)

    if not mkt:
        raise HTTPException(status_code=404, detail={"detail": "Token not found", "identifier": identifier})

    symbol = s(mkt.get("symbol")).upper()
    return {
        "ok": True,
        "identifier": identifier,
        "id": mkt.get("id"),
        "coingecko_id": mkt.get("id") or mkt.get("coingecko_id"),
        "symbol": symbol,
        "name": mkt.get("name"),
        "logo": mkt.get("image") or mkt.get("logo"),
        "image": mkt.get("image") or mkt.get("logo"),
        "rank": mkt.get("rank"),
        "price_raw": mkt.get("price_raw"),
        "price": mkt.get("price"),
        "market_cap_raw": mkt.get("market_cap_raw"),
        "market_cap": mkt.get("market_cap"),
        "fdv_raw": mkt.get("fdv_raw"),
        "fdv": mkt.get("fdv"),
        "volume_24h_raw": mkt.get("volume_24h_raw"),
        "volume_24h": mkt.get("volume_24h"),
        "change_24h": mkt.get("change_24h"),
        "change_7d": mkt.get("change_7d"),
        "change_30d": mkt.get("change_30d"),
        "circulating_supply_raw": mkt.get("circulating_supply_raw"),
        "circulating_supply": tok(mkt.get("circulating_supply_raw"), symbol),
        "total_supply_raw": mkt.get("total_supply_raw"),
        "total_supply": tok(mkt.get("total_supply_raw"), symbol) if n(mkt.get("total_supply_raw")) else "Not available",
        "max_supply_raw": mkt.get("max_supply_raw"),
        "max_supply": tok(mkt.get("max_supply_raw"), symbol) if n(mkt.get("max_supply_raw")) else "Not available",
        "sparkline_7d": [],
        "price_cache_ttl_seconds": PRICE_TTL,
        "refreshed": bool(refresh or force),
        "last_updated_at": mkt.get("last_updated_at"),
        "stage": "header",
    }


@app.get("/tokens/{identifier}")
def token_detail(identifier: str):
    mr = top_market_by_identifier(identifier)
    if mr is None:
        mr = live_cmc_token_lookup(identifier)
    d = build_detail(identifier, market_row=mr)
    if d.get("token", {}).get("data_source_internal") == "coingecko_only" and n(d.get("live_market_data", {}).get("price_raw")) == 0:
        mr = live_cmc_token_lookup(identifier, force=True)
        if mr:
            d = build_detail(identifier, market_row=mr)
        if d.get("token", {}).get("data_source_internal") == "coingecko_only" and n(d.get("live_market_data", {}).get("price_raw")) == 0:
            raise HTTPException(status_code=404, detail={"detail": "Token not found", "identifier": identifier})
    return d


@app.get("/tokens/{identifier}/summary")
def token_summary(identifier: str):
    d = token_detail(identifier)
    keys = [
        "token",
        "market_data",
        "live_market_data",
        "global_metrics",
        "supply_status",
        "unclassified_info",
        "pie_chart_breakdown",
        "events_summary",
        "next_unlock",
        "tge",
        "tge_section",
        "live_value_rules",
        "app_views",
    ]
    return {k: d.get(k) for k in keys}


@app.get("/tokens/{identifier}/supply")
def token_supply(identifier: str):
    """Stage 3 detail page endpoint: locked/unlocked supply without allocations/events."""
    mr = top_market_by_identifier(identifier)
    d = build_detail(identifier, market_row=mr)
    return {
        "ok": True,
        "token": d.get("token"),
        "live_market_data": d.get("live_market_data"),
        "market_data": d.get("market_data"),
        "supply_status": d.get("supply_status"),
        "global_metrics": d.get("global_metrics"),
        "unclassified_info": d.get("unclassified_info"),
        "pie_chart_breakdown": d.get("pie_chart_breakdown"),
        "tge": d.get("tge"),
        "live_value_rules": d.get("live_value_rules"),
        "stage": "supply",
    }


@app.get("/tokens/{identifier}/allocations")
def allocations(identifier: str):
    mr = top_market_by_identifier(identifier)
    d = build_detail(identifier, market_row=mr)
    return {
        "token": d.get("token", {}),
        "global_metrics": d.get("global_metrics", {}),
        "supply_status": d.get("supply_status", {}),
        "unclassified_info": d.get("unclassified_info", {}),
        "live_market_data": d.get("live_market_data", {}),
        "live_value_rules": d.get("live_value_rules", {}),
        "count": len(d.get("allocations", [])),
        "allocations": d.get("allocations", []),
        "items": d.get("allocations", []),
    }


@app.get("/tokens/{identifier}/events")
def events(
    identifier: str,
    filter: str = Query("future", pattern="^(future|past|today|all|7d|30d)$"),
    page: int = Query(1, ge=1),
    limit: int = Query(DEFAULT_EVENT_LIMIT, ge=1, le=2000),
):
    """Paginated unlock events for detail page Load More / page button UI."""
    mr = top_market_by_identifier(identifier)
    d = build_detail(identifier, market_row=mr)
    key_map = {
        "past": "past_events",
        "today": "today_events",
        "all": "all_events",
    }

    if filter in {"7d", "30d"}:
        window_days = 7 if filter == "7d" else 30
        evs = []
        for e in d.get("all_events", []) or []:
            try:
                days_left = int(n(e.get("days_left"), 999999))
            except Exception:
                days_left = 999999
            if days_left >= 0 and days_left <= window_days:
                evs.append(e)
    else:
        evs = d.get(key_map.get(filter, "future_events"), []) or []

    total = len(evs)
    start = (page - 1) * limit
    end = start + limit
    page_events = evs[start:end]
    total_pages = max(1, math.ceil(total / limit)) if total else 0
    has_next = end < total
    has_previous = page > 1 and total > 0

    return {
        "filter": filter,
        "page": page,
        "limit": limit,
        "count": len(page_events),
        "page_count": len(page_events),
        "total": total,
        "total_count": total,
        "total_pages": total_pages,
        "has_next": has_next,
        "has_previous": has_previous,
        "next_page": page + 1 if has_next else None,
        "previous_page": page - 1 if has_previous else None,
        "events": page_events,
        "items": page_events,
        "page_button": {
            "enabled": has_next,
            "label": "Load More",
            "next_page": page + 1 if has_next else None,
            "endpoint": f"/tokens/{identifier}/events?filter={filter}&page={page + 1}&limit={limit}",
        },
        "events_summary": d.get("events_summary", {}),
        "token": d.get("token", {}),
        "live_market_data": d.get("live_market_data", {}),
        "live_value_rules": d.get("live_value_rules", {}),
        "stage": "events",
        "lazy_loading_note": "Default limit is 10. Load past events only when the Past tab is opened.",
    }


@app.get("/tokens/{identifier}/history")
def history(
    identifier: str,
    filter: str = Query("all", pattern="^(future|past|today|all)$"),
    page: int = Query(1, ge=1),
    limit: int = Query(DEFAULT_EVENT_LIMIT, ge=1, le=2000),
):
    return events(identifier, filter, page, limit)





def _cg_chart_cache_get(alias: Any) -> str:
    ck = f"cg_chart_id_{key(alias)}"
    cached = cache_get(MARKET_CACHE, ck)
    if isinstance(cached, dict) and time.time() - n(cached.get("ts"), 0.0) < SEARCH_TTL:
        val = cached.get("data")
        if isinstance(val, str) and val:
            return val
    return ""


def _cg_chart_cache_put(chart_id: str, aliases: List[Any]) -> None:
    cid = key(chart_id)
    if not cid:
        return
    now = time.time()
    for alias in aliases:
        a = key(alias)
        if a:
            cache_set(MARKET_CACHE, f"cg_chart_id_{a}", {"ts": now, "data": cid})


COINGECKO_CHART_ID_OVERRIDES: Dict[str, List[str]] = {
    # Hard, safe mappings where CMC/manual slug is known to differ from CoinGecko chart id.
    "btc": ["bitcoin"],
    "bitcoin": ["bitcoin"],
    "wld": ["worldcoin", "worldcoin-wld"],
    "worldcoin": ["worldcoin", "worldcoin-wld"],
    "worldcoin-org": ["worldcoin", "worldcoin-wld"],
    "worldcoin-wld": ["worldcoin-wld", "worldcoin"],
}


def _add_chart_candidate(out: List[str], seen: set, value: Any) -> None:
    cid = key(value)
    if cid and cid not in seen:
        seen.add(cid)
        out.append(cid)


def coingecko_search_candidate_ids(query: str, symbol: str = "", name: str = "", max_results: int = 8) -> List[str]:
    """Return possible CoinGecko ids using /search, ranked by symbol/name/rank.

    CMC/manual token ids are not always CoinGecko ids. This prevents chart tabs
    from failing for coins such as WLD where CMC uses worldcoin-org but
    CoinGecko chart id may be worldcoin/worldcoin-wld.
    """
    q = s(query or name or symbol)
    if not q:
        return []
    cache_key = f"cg_search_candidates_{key(q)}_{key(symbol)}_{key(name)}"
    cached = cache_get(MARKET_CACHE, cache_key)
    if isinstance(cached, dict) and time.time() - n(cached.get("ts"), 0.0) < SEARCH_TTL:
        data = cached.get("data")
        if isinstance(data, list):
            return [key(x) for x in data if key(x)][:max_results]

    payload = cg_get("/search", {"query": q}, timeout=EXTERNAL_API_TIMEOUT)
    coins = payload.get("coins") if isinstance(payload, dict) else []
    if not isinstance(coins, list):
        return []

    symbol_u = s(symbol).upper()
    name_l = low(name or q)
    q_l = low(q)
    q_key = key(q)
    scored: List[Tuple[int, int, str]] = []
    for c in coins:
        if not isinstance(c, dict):
            continue
        cid = key(c.get("id"))
        if not cid:
            continue
        csym = s(c.get("symbol")).upper()
        cname = low(c.get("name"))
        rank = int(n(c.get("market_cap_rank"), 999999999))
        score = 0
        if symbol_u and csym == symbol_u:
            score += 500
        if name_l and cname == name_l:
            score += 350
        if q_l and cname == q_l:
            score += 300
        if cid == q_key:
            score += 220
        if q_key and (cid.startswith(q_key) or q_key.startswith(cid)):
            score += 120
        if rank > 0 and rank < 1000:
            score += max(0, 1000 - min(rank, 1000)) // 10
        scored.append((-score, rank, cid))

    scored.sort()
    out: List[str] = []
    seen = set()
    for _neg_score, _rank, cid in scored:
        _add_chart_candidate(out, seen, cid)
        if len(out) >= max_results:
            break

    if out:
        cache_set(MARKET_CACHE, cache_key, {"ts": time.time(), "data": out})
    return out


def coingecko_search_best_id(query: str, symbol: str = "", name: str = "") -> str:
    candidates = coingecko_search_candidate_ids(query, symbol=symbol, name=name, max_results=1)
    return candidates[0] if candidates else ""


def coingecko_chart_candidates(identifier: str, mkt: Optional[Dict[str, Any]], meta: Optional[Dict[str, Any]]) -> List[str]:
    mkt = mkt or {}
    meta = meta or {}
    out: List[str] = []
    seen = set()

    alias_values = [
        identifier,
        mkt.get("id"), mkt.get("coingecko_id"), mkt.get("slug"), mkt.get("cmc_slug"),
        mkt.get("symbol"), mkt.get("name"),
        meta.get("id"), meta.get("coingecko_id"), meta.get("slug"), meta.get("symbol"), meta.get("name"),
    ]

    # First use a previously proven working chart id.
    for alias in alias_values:
        cached_id = _cg_chart_cache_get(alias)
        if cached_id:
            _add_chart_candidate(out, seen, cached_id)

    # Then use safe overrides before unreliable CMC/manual slugs.
    for alias in alias_values:
        ak = key(alias)
        for override_id in COINGECKO_CHART_ID_OVERRIDES.get(ak, []):
            _add_chart_candidate(out, seen, override_id)

    # Try likely explicit ids/slugs next.
    for alias in [
        mkt.get("coingecko_id"), mkt.get("id"), mkt.get("slug"), mkt.get("cmc_slug"),
        meta.get("coingecko_id"), meta.get("id"), meta.get("slug"), identifier,
    ]:
        _add_chart_candidate(out, seen, alias)

    # Finally ask CoinGecko search by name/symbol and keep multiple candidates.
    symbol = s(mkt.get("symbol") or meta.get("symbol"))
    name = s(mkt.get("name") or meta.get("name"))
    for q in uniq([name, symbol, identifier]):
        for cid in coingecko_search_candidate_ids(q, symbol=symbol, name=name, max_results=8):
            _add_chart_candidate(out, seen, cid)

    return out or [key(identifier)]


def fetch_first_coingecko_chart(candidates: List[str], params: Dict[str, Any]) -> Tuple[Any, str]:
    """Fetch candidate CoinGecko charts in a small parallel batch.

    The batch size is deliberately capped to avoid hammering CoinGecko while
    removing the slow sequential one-by-one wait for common id mismatches.
    """
    clean_candidates = uniq([key(c) for c in candidates if key(c)])
    if not clean_candidates:
        return None, ""

    max_workers = max(1, min(CHART_PARALLEL_CANDIDATES, len(clean_candidates)))
    batch = clean_candidates[:max_workers]

    def fetch_one(cid: str) -> Tuple[str, Any]:
        return cid, cg_get(f"/coins/{cid}/market_chart", params, timeout=EXTERNAL_API_TIMEOUT)

    with ThreadPoolExecutor(max_workers=max_workers) as executor:
        futures = {executor.submit(fetch_one, cid): cid for cid in batch}
        for future in as_completed(futures):
            cid = futures[future]
            try:
                returned_id, payload = future.result(timeout=EXTERNAL_API_TIMEOUT + 2)
            except Exception:
                continue
            if isinstance(payload, dict) and isinstance(payload.get("prices"), list) and payload.get("prices"):
                for f in futures:
                    if f is not future:
                        f.cancel()
                return payload, returned_id or cid

    # Fall back to the remaining candidates sequentially so we still preserve
    # high recall without launching too many API calls at once.
    for cid in clean_candidates[max_workers:]:
        payload = cg_get(f"/coins/{cid}/market_chart", params, timeout=EXTERNAL_API_TIMEOUT)
        if isinstance(payload, dict) and isinstance(payload.get("prices"), list) and payload.get("prices"):
            return payload, cid

    return None, ""


@app.get("/tokens/{identifier}/chart")
def chart(
    identifier: str,
    range: str = Query("7d", pattern="^(1d|7d|30d|90d)$"),
    force: bool = Query(False),
):
    """Real historical chart data from CoinGecko market_chart.

    Only 1D/7D/30D/90D are supported. If a CMC/manual id does not work as a
    CoinGecko chart id, the backend resolves and caches the correct chart id.
    """
    if range not in {"1d", "7d", "30d", "90d"}:
        range = "7d"

    mkt = top_market_by_identifier(identifier, allow_network=True)
    if not mkt:
        mkt = live_cmc_token_lookup(identifier)

    meta: Dict[str, Any] = {}
    rec, _source = find_manual_master(identifier)
    if rec:
        raw = rec.get("data", {})
        meta = rec.get("meta", token_meta(raw))

    if not mkt and meta:
        mkt = fallback_market(rec.get("data", {}) if rec else {}, key(meta.get("coingecko_id") or meta.get("slug") or identifier))

    base_id = key((mkt or {}).get("id") or (mkt or {}).get("coingecko_id") or meta.get("coingecko_id") or meta.get("slug") or identifier)
    token_obj = {
        "id": base_id,
        "slug": base_id,
        "symbol": (mkt or {}).get("symbol") or meta.get("symbol"),
        "name": (mkt or {}).get("name") or meta.get("name"),
        "coingecko_id": base_id,
        "logo": (mkt or {}).get("image") or (mkt or {}).get("logo") or meta.get("logo"),
        "image": (mkt or {}).get("image") or (mkt or {}).get("logo") or meta.get("logo"),
        "rank": (mkt or {}).get("rank") or meta.get("rank"),
    }

    days = chart_days_for_range(range)
    forced_interval = chart_interval_for_range(range)
    interval_label = forced_interval or "auto"
    ck_hash = hashlib.md5(json.dumps([identifier, base_id, range, days, interval_label], sort_keys=True).encode()).hexdigest()[:12]
    ck = f"chart_v5_{ck_hash}"
    now = time.time()

    cached_chart_entry = cache_get(CHART_CACHE, ck)
    if not force and isinstance(cached_chart_entry, dict):
        cached_chart = cached_chart_entry.get("data") if isinstance(cached_chart_entry, dict) else None
        cached_source = low((cached_chart or {}).get("source")) if isinstance(cached_chart, dict) else ""
        cache_age = now - float(cached_chart_entry.get("ts") or 0)
        # Real CoinGecko chart can use normal TTL. Estimated/fallback charts are
        # short-lived because they may only exist while CoinGecko/search is slow.
        # This prevents the Flutter chart from staying stuck on fallback after
        # the correct CoinGecko id becomes available.
        cache_ttl = 20 if any(x in cached_source for x in ["fallback", "estimated", "unavailable", "empty"]) else CHART_TTL
        if cache_age < cache_ttl:
            return cached_chart

    params: Dict[str, Any] = {"vs_currency": "usd", "days": days}
    if forced_interval:
        params["interval"] = forced_interval

    candidates = coingecko_chart_candidates(identifier, mkt, meta)
    data, working_id = fetch_first_coingecko_chart(candidates, params)

    if not (isinstance(data, dict) and isinstance(data.get("prices"), list) and data.get("prices")):
        print(f"[{_cache_timestamp()}] CoinGecko chart empty for {identifier}/{range}; retrying once after 2s")
        time.sleep(2)
        data, working_id = fetch_first_coingecko_chart(candidates, params)

    if isinstance(data, dict) and isinstance(data.get("prices"), list) and data.get("prices"):
        token_obj["id"] = working_id
        token_obj["slug"] = working_id
        token_obj["coingecko_id"] = working_id
        _cg_chart_cache_put(working_id, [identifier, base_id, token_obj.get("symbol"), token_obj.get("name"), (mkt or {}).get("cmc_slug")])
        out = normalized_chart_payload(
            token=token_obj,
            range_name=range,
            interval=interval_label,
            source="coingecko_market_chart",
            prices=data.get("prices") or [],
            market_caps=data.get("market_caps") or [],
            total_volumes=data.get("total_volumes") or [],
        )
    else:
        d = build_detail(identifier, market_row=mkt)
        out = fallback_chart_from_detail(d, range)
        out["token"] = token_obj
        if not out.get("prices"):
            estimated = estimated_chart_from_market(token_obj, mkt, d, range)
            if estimated.get("prices"):
                out = estimated
            else:
                out["source"] = "chart_unavailable"

    # If a real chart already exists in cache, do not replace it with a fallback
    # from a temporary CoinGecko failure unless force was explicitly requested.
    out_source = low(out.get("source")) if isinstance(out, dict) else ""
    existing_entry = cache_get(CHART_CACHE, ck)
    existing = existing_entry.get("data") if isinstance(existing_entry, dict) else None
    existing_source = low((existing or {}).get("source")) if isinstance(existing, dict) else ""
    if (
        not force
        and isinstance(existing, dict)
        and existing.get("prices")
        and existing_source == "coingecko_market_chart"
        and any(x in out_source for x in ["fallback", "estimated", "unavailable", "empty"])
    ):
        return existing

    cache_set(CHART_CACHE, ck, {"ts": now, "data": out})
    return out


@app.get("/api/v1/coins/{identifier}/chart")
def api_v1_coin_chart(
    identifier: str,
    range: str = Query("7d", pattern="^(1d|7d|30d|90d)$"),
    force: bool = Query(False),
):
    return chart(identifier, range, force)


@app.get("/today")
def today():
    evs = collect_events(0, limit=50000, use_cache=False)
    evs_sorted = sorted(evs, key=lambda e: n(e.get("total_usd")), reverse=True)
    total = sum(n(e.get("total_usd")) for e in evs_sorted)
    coin_ids = set()
    for e in evs_sorted:
        tok_obj = e.get("token") if isinstance(e.get("token"), dict) else {}
        k = key(tok_obj.get("id") or tok_obj.get("coingecko_id") or e.get("coingecko_id") or e.get("symbol") or e.get("name"))
        if k:
            coin_ids.add(k)
    return {
        "date": today_date().isoformat(),
        "count": len(evs_sorted),              # event/unlock count shown on dashboard
        "event_count": len(evs_sorted),
        "coin_count": len(coin_ids),           # unique token count for reference
        "total_value_usd": total,
        "total_value_usd_fmt": usd(total),
        "events": evs_sorted,
        "items": evs_sorted,
        "source_note": "Today unlocks are scanned from all manual JSON files plus MASTER_BACKUP.json, not from currently loaded top-token cards.",
    }



@app.get("/unlocks-summary")
def unlocks_summary(
    compute: bool = Query(False),
    event_limit: int = Query(10, ge=0, le=100),
):
    """Unlock summary endpoint.

    Default is instant/empty because dashboard must not calculate unlock cards.
    Use /unlocks-summary?compute=true only from Calendar/admin screens.
    """
    def empty_window(days: int) -> Dict[str, Any]:
        return {
            "days": days,
            "count": 0,
            "event_count": 0,
            "coin_count": 0,
            "total_value_usd": 0,
            "total_value_usd_fmt": "$0.00",
            "events": [],
            "items": [],
            "data_ready": False,
            "disabled_for_dashboard_speed": True,
        }

    if not compute:
        windows = {
            "today": empty_window(0),
            "seven_days": empty_window(7),
            "thirty_days": empty_window(30),
        }
    else:
        windows = unlock_windows_data()
        for k in ["today", "seven_days", "thirty_days"]:
            if isinstance(windows.get(k), dict):
                windows[k]["events"] = (windows[k].get("events") or [])[:event_limit]
                windows[k]["items"] = (windows[k].get("items") or [])[:event_limit]

    return {
        "date": today_date().isoformat(),
        "compute": compute,
        "today": windows["today"],
        "seven_days": windows["seven_days"],
        "thirty_days": windows["thirty_days"],
        "summary_cards": [] if not compute else [
            {"title": "Today Unlocks", "days": 0, "count": windows["today"]["count"], "event_count": windows["today"]["count"], "coin_count": windows["today"].get("coin_count", 0), "display": str(windows["today"]["count"]), "total_value_usd": windows["today"]["total_value_usd"]},
            {"title": "7D Unlocks", "days": 7, "count": windows["seven_days"]["count"], "event_count": windows["seven_days"]["count"], "coin_count": windows["seven_days"].get("coin_count", 0), "display": str(windows["seven_days"]["count"]), "total_value_usd": windows["seven_days"]["total_value_usd"]},
            {"title": "30D Unlocks", "days": 30, "count": windows["thirty_days"]["count"], "event_count": windows["thirty_days"]["count"], "coin_count": windows["thirty_days"].get("coin_count", 0), "display": str(windows["thirty_days"]["count"]), "total_value_usd": windows["thirty_days"]["total_value_usd"]},
        ],
        "price_cache_ttl_seconds": PRICE_TTL,
        "search_cache_ttl_seconds": SEARCH_TTL,
        "note": "Default response is instant/empty. Heavy calculation runs only with compute=true.",
    }



@app.get("/calendar")
def calendar(
    days: int = Query(30, ge=0, le=3650),
    limit_per_day: int = Query(50, ge=1, le=500),
    limit: int = Query(5000, ge=1, le=50000),
    page: int = Query(1, ge=1),
    page_size: int = Query(50, ge=1, le=500),
):
    """Calendar page endpoint.

    Returns event rows under both `events` and `items`. Grouped date rows are
    still available under `calendar` and `calendar_items`. This keeps the
    Flutter list contract consistent with /api/v1/unlocks while preserving the
    old grouped calendar payload.
    """
    cache_key = f"calendar_v2:days={days}:limit_per_day={limit_per_day}:limit={limit}:page={page}:page_size={page_size}:date={today_date().isoformat()}:sig={unlock_cache_signature()}"
    cached = endpoint_cache_get(cache_key, UNLOCK_ENDPOINT_TTL)
    if cached:
        return cached

    evs = [attach_event_navigation_fields(e) for e in collect_events(days, limit=limit)]
    by_date: Dict[str, Dict[str, Any]] = {}

    for e in evs:
        d = s(e.get("date"))[:10]
        if not d:
            continue

        if d not in by_date:
            by_date[d] = {
                "date": d,
                "count": 0,
                "total_tokens_usd": 0.0,
                "total_tokens_usd_fmt": "$0.00",
                "events": [],
            }

        by_date[d]["count"] += 1
        by_date[d]["total_tokens_usd"] += n(e.get("total_usd"))
        if len(by_date[d]["events"]) < limit_per_day:
            by_date[d]["events"].append(e)

    for v in by_date.values():
        v["total_tokens_usd_fmt"] = usd(v["total_tokens_usd"])
        v["events"].sort(key=lambda e: n(e.get("total_usd")), reverse=True)

    calendar_rows = [by_date[k] for k in sorted(by_date.keys())]

    def unique_coin_count(rows: List[Dict[str, Any]]) -> int:
        ids = set()
        for e in rows:
            tok_obj = e.get("token") if isinstance(e.get("token"), dict) else {}
            k = key(tok_obj.get("id") or tok_obj.get("coingecko_id") or e.get("coingecko_id") or e.get("symbol") or e.get("name"))
            if k:
                ids.add(k)
        return len(ids)

    def pack(days_value: int, rows: List[Dict[str, Any]]) -> Dict[str, Any]:
        rows = sorted(rows, key=lambda e: n(e.get("total_usd")), reverse=True)
        total_value = total_event_value(rows)
        return {
            "days": days_value,
            "count": len(rows),
            "event_count": len(rows),
            "coin_count": unique_coin_count(rows),
            "total_value_usd": total_value,
            "total_value_usd_fmt": usd(total_value),
            "events": rows[:limit_per_day],
            "items": rows[:limit_per_day],
            "data_ready": True,
        }

    today_rows = [e for e in evs if e.get("is_today")]
    seven_rows = [e for e in evs if not e.get("is_past") and n(e.get("days_left"), 999999) <= 7]
    thirty_rows = [e for e in evs if not e.get("is_past") and n(e.get("days_left"), 999999) <= 30]

    windows = {
        "today": pack(0, today_rows),
        "seven_days": pack(7, seven_rows),
        "thirty_days": pack(30, thirty_rows),
    }

    flat_events = sorted(evs, key=lambda e: (s(e.get("date")), -n(e.get("total_usd"))))
    start = (page - 1) * page_size
    end_page = start + page_size
    page_events = flat_events[start:end_page]
    has_more = end_page < len(flat_events)
    button_base = "/calendar"
    unique_tokens = unique_tokens_from_events(flat_events)

    payload = {
        "days": days,
        "page": page,
        "page_size": page_size,
        "total_events": len(flat_events),
        "total_tokens": len(unique_tokens),
        "has_more": has_more,
        "next_page": page + 1 if has_more else None,
        "events": page_events,
        "data": page_events,
        "items": page_events,
        "tokens": unique_tokens,
        "count": len(evs),
        "calendar": calendar_rows,
        "calendar_items": calendar_rows,
        "today": windows["today"],
        "today_unlocks": windows["today"]["events"],
        "seven_days": windows["seven_days"],
        "seven_day_unlocks": windows["seven_days"]["events"],
        "thirty_days": windows["thirty_days"],
        "thirty_day_unlocks": windows["thirty_days"]["events"],
        "summary_cards": [
            {"title": "Today Unlocks", "days": 0, "count": windows["today"].get("coin_count", windows["today"]["count"]), "event_count": windows["today"]["count"], "total_value_usd": windows["today"]["total_value_usd"], "display": str(windows["today"].get("coin_count", windows["today"]["count"]))},
            {"title": "7D Unlocks", "days": 7, "count": windows["seven_days"].get("coin_count", windows["seven_days"]["count"]), "event_count": windows["seven_days"]["count"], "total_value_usd": windows["seven_days"]["total_value_usd"], "display": str(windows["seven_days"].get("coin_count", windows["seven_days"]["count"]))},
            {"title": "30D Unlocks", "days": 30, "count": windows["thirty_days"].get("coin_count", windows["thirty_days"]["count"]), "event_count": windows["thirty_days"]["count"], "total_value_usd": windows["thirty_days"]["total_value_usd"], "display": str(windows["thirty_days"].get("coin_count", windows["thirty_days"]["count"]))},
        ],
        "buttons": {
            "today": {"label": "Today", "endpoint": f"{button_base}?days=0&page=1&page_size={page_size}"},
            "seven_days": {"label": "7D", "endpoint": f"{button_base}?days=7&page=1&page_size={page_size}"},
            "thirty_days": {"label": "30D", "endpoint": f"{button_base}?days=30&page=1&page_size={page_size}"},
            "load_more": {
                "enabled": has_more,
                "label": "Load More",
                "next_page": page + 1 if has_more else None,
                "endpoint": f"{button_base}?days={days}&page={page + 1}&page_size={page_size}" if has_more else None,
            },
        },
        "api_v1_buttons": {
            "today": {"label": "Today", "endpoint": f"/api/v1/calendar?days=0&page=1&page_size={page_size}"},
            "seven_days": {"label": "7D", "endpoint": f"/api/v1/calendar?days=7&page=1&page_size={page_size}"},
            "thirty_days": {"label": "30D", "endpoint": f"/api/v1/calendar?days=30&page=1&page_size={page_size}"},
            "load_more": {
                "enabled": has_more,
                "label": "Load More",
                "next_page": page + 1 if has_more else None,
                "endpoint": f"/api/v1/calendar?days={days}&page={page + 1}&page_size={page_size}" if has_more else None,
            },
        },
        "price_cache_ttl_seconds": PRICE_TTL,
        "search_cache_ttl_seconds": SEARCH_TTL,
        "note": "Calendar computes unlock data only when Calendar is opened. `items` now mirrors `events`; grouped rows remain under `calendar` and `calendar_items`.",
    }
    return endpoint_cache_put(cache_key, payload)


@app.get("/top-unlocks")
def top_unlocks(
    days: int = Query(30, ge=0, le=3650),
    limit: int = Query(20, ge=1, le=200),
):
    evs = collect_events(days, limit=50000)
    evs.sort(key=lambda e: n(e.get("total_usd")), reverse=True)
    total = sum(n(e.get("total_usd")) for e in evs)

    return {
        "days": days,
        "limit": limit,
        "count": len(evs),
        "total_value_usd": total,
        "total_value_usd_fmt": usd(total),
        "events": evs[:limit],
        "items": evs[:limit],
    }


@app.get("/top50")
def top50():
    return build_app_rows(50)


def build_with_unlocks_payload(limit: int = 200) -> Dict[str, Any]:
    limit = max(1, min(int(limit), APP_TOKEN_LIMIT))
    cache_key = f"with_unlocks_v2:limit={limit}:date={today_date().isoformat()}:sig={unlock_cache_signature()}"
    cached = endpoint_cache_get(cache_key, UNLOCK_ENDPOINT_TTL)
    if cached:
        return cached

    markets = cached_top_market_rows(APP_TOKEN_LIMIT, allow_network=False, sparkline=False)[:APP_TOKEN_LIMIT]
    rows: List[Dict[str, Any]] = []
    seen = set()

    for mkt in markets:
        rec, source, match_on = find_unlock_record_for_market(mkt)
        if not rec:
            continue
        raw = rec.get("data", {})
        if not raw_has_event_data(raw):
            continue
        try:
            row = light_row_from_market(mkt)
        except Exception:
            continue
        ident = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
        if ident and ident in seen:
            continue
        seen.add(ident)
        preview = next_unlock_preview_from_record(rec, mkt)
        row.update({
            "has_unlock_data": True,
            "data_source_internal": source,
            "unlock_data_source": source,
            "unlock_match_on": match_on,
            **preview,
        })
        rows.append(row)

    # ALWAYS do a second pass over all manual/master records to catch tokens that
    # were not matched during the top-market loop above. This happens when:
    #   - A token is ranked outside the top-1000 market cache
    #   - A CoinGecko/CMC id mismatch means find_unlock_record_for_market missed it
    #   - The market cache was only partially warm at request time
    # Previously this block was gated on `not rows and not markets`, which meant
    # any token not in the top-1000 was silently dropped once the cache was warm.
    for rec, source in records_for_events():
        raw = rec.get("data", {})
        meta = rec.get("meta", {}) or token_meta(raw)
        cg_id = key(meta.get("coingecko_id") or meta.get("slug") or meta.get("symbol") or meta.get("name"))
        if cg_id and cg_id in seen:
            continue  # already included via top-market loop above — skip duplicate
        mkt = fallback_market(raw, cg_id)
        # Try to find a matching market row for better price/rank enrichment
        mkt_from_cache = (
            TOP_MARKETS_INDEX.get(cg_id)
            or TOP_MARKETS_INDEX.get(key(meta.get("symbol")))
            or TOP_MARKETS_INDEX.get(key(meta.get("name")))
        )
        if isinstance(mkt_from_cache, dict) and mkt_from_cache:
            mkt = mkt_from_cache
        row = manual_search_row(rec, "") or light_row_from_market(mkt)
        ident = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
        if ident and ident in seen:
            continue
        seen.add(ident)
        row.update({
            "has_unlock_data": True,
            "data_source_internal": source,
            "unlock_data_source": source,
            "unlock_match_on": "manual-master-direct",
            **next_unlock_preview_from_record(rec, mkt),
        })
        rows.append(row)
        if len(rows) >= limit:
            break

    rows.sort(key=lambda r: int(n(r.get("rank"), 999999999)) if n(r.get("rank"), 0) else 999999999)
    page_rows = rows[:limit]
    wld_rows = [r for r in rows if s(r.get("symbol")).upper() == "WLD" or "worldcoin" in low(r.get("name"))]
    payload = {
        "count": len(page_rows),
        "total": len(rows),
        "tokens_with_unlock_data": len(rows),
        "tokens": page_rows,
        "items": page_rows,
        "data": page_rows,
        "key_contract": "tokens/items/data are all token rows for /with-unlocks",
        "debug_wld_present": bool(wld_rows),
        "debug_wld_sample": wld_rows[:3],
        "top_market_cache_count": len(markets),
        "manual_records_with_events": len(records_for_events()),
    }
    if os.getenv("DEBUG_UNLOCKS", "").strip().lower() in {"1", "true", "yes", "on"}:
        print("/with-unlocks WLD trace:", json.dumps(payload.get("debug_wld_sample"), ensure_ascii=False)[:2000])
    return endpoint_cache_put(cache_key, payload)


@app.get("/with-unlocks")
def with_unlocks(limit: int = Query(200, ge=1, le=1000)):
    return build_with_unlocks_payload(limit)


@app.get("/api/v1/unlocks-coins")
def api_v1_unlocks_coins(
    page: int = Query(1, ge=1),
    limit: int = Query(10, ge=1, le=50),
):
    all_data = build_with_unlocks_payload(limit=1000)
    rows = all_data.get("tokens") or all_data.get("items") or []
    total = len(rows)
    start = (page - 1) * limit
    end = start + limit
    page_rows = rows[start:end]
    return {
        "page": page,
        "limit": limit,
        "total": total,
        "has_more": end < total,
        "tokens": page_rows,
        "items": page_rows,
    }


@app.get("/chains")
def chains():
    # This route appears to be incomplete in your original code
    # Adding a basic implementation
    return {"message": "Chains endpoint", "status": "available"}


# ============================================================
# WATCHLIST / PORTFOLIO
# ============================================================

class WatchItem(BaseModel):
    identifier: str


class PortfolioItem(BaseModel):
    identifier: str
    amount: float = 0.0
    average_buy_price: float = 0.0


@app.get("/watchlist")
def get_watchlist():
    items = read_json(WATCHLIST_FILE, [])
    tokens_out = []

    for ident in items:
        try:
            tokens_out.append(token_detail(ident))
        except Exception:
            tokens_out.append({"identifier": ident, "error": "Token not found"})

    return {"count": len(items), "items": items, "tokens": tokens_out}


@app.post("/watchlist")
def add_watchlist(item: WatchItem):
    items = read_json(WATCHLIST_FILE, [])
    ident = key(item.identifier)

    if ident not in items:
        items.append(ident)
        write_json(WATCHLIST_FILE, items)

    return {"ok": True, "items": items}


@app.delete("/watchlist/{identifier}")
def delete_watchlist(identifier: str):
    items = read_json(WATCHLIST_FILE, [])
    ident = key(identifier)
    items = [x for x in items if key(x) != ident]
    write_json(WATCHLIST_FILE, items)
    return {"ok": True, "items": items}


@app.get("/portfolio")
def get_portfolio():
    items = read_json(PORTFOLIO_FILE, [])
    out = []
    total_value = 0.0
    total_cost = 0.0

    for item in items:
        try:
            d = token_detail(item.get("identifier"))
            price = n(d.get("live_market_data", {}).get("price_raw"))
            amount = n(item.get("amount"))
            avg = n(item.get("average_buy_price"))

            value = amount * price
            cost = amount * avg

            total_value += value
            total_cost += cost

            out.append(
                {
                    **item,
                    "token": d.get("token"),
                    "price": price,
                    "price_fmt": price_fmt(price),
                    "value_usd": value,
                    "value_usd_fmt": usd(value),
                    "cost_usd": cost,
                    "cost_usd_fmt": usd(cost),
                    "pnl_usd": value - cost,
                    "pnl_usd_fmt": usd(value - cost),
                }
            )

        except Exception:
            out.append({**item, "error": "Token not found"})

    return {
        "count": len(items),
        "total_value_usd": total_value,
        "total_value_usd_fmt": usd(total_value),
        "total_cost_usd": total_cost,
        "total_cost_usd_fmt": usd(total_cost),
        "total_pnl_usd": total_value - total_cost,
        "total_pnl_usd_fmt": usd(total_value - total_cost),
        "items": out,
    }


@app.post("/portfolio")
def add_portfolio(item: PortfolioItem):
    items = read_json(PORTFOLIO_FILE, [])
    ident = key(item.identifier)
    found = False

    for x in items:
        if key(x.get("identifier")) == ident:
            x["amount"] = item.amount
            x["average_buy_price"] = item.average_buy_price
            found = True
            break

    if not found:
        items.append(
            {
                "identifier": ident,
                "amount": item.amount,
                "average_buy_price": item.average_buy_price,
            }
        )

    write_json(PORTFOLIO_FILE, items)
    return {"ok": True, "items": items}


@app.delete("/portfolio/{identifier}")
def delete_portfolio(identifier: str):
    items = read_json(PORTFOLIO_FILE, [])
    ident = key(identifier)
    items = [x for x in items if key(x.get("identifier")) != ident]
    write_json(PORTFOLIO_FILE, items)
    return {"ok": True, "items": items}


# ============================================================
# API V1 CACHE / NEWS / FEAR-GREED / PAGINATED COINS
# ============================================================

def _cache_timestamp() -> str:
    return datetime.utcnow().replace(microsecond=0).isoformat() + "Z"


def _safe_cache_part(value: Any) -> str:
    raw = s(value) or "default"
    safe = []
    for ch in raw:
        if ch.isalnum() or ch in {"-", "_"}:
            safe.append(ch)
        else:
            safe.append("_")
    out = "".join(safe).strip("_")
    return out[:80] or "default"


def make_user_cache_key(user_id: str, endpoint: str) -> str:
    return f"cache_{_safe_cache_part(user_id)}_{_safe_cache_part(endpoint)}"


def cache_path_for_key(cache_key: str) -> Path:
    return CACHE_DIR / f"{_safe_cache_part(cache_key)}.json"


def log_cache(status: str, cache_key: str) -> None:
    print(f"[{_cache_timestamp()}] X-Cache:{status.upper()} key={cache_key}")


def read_user_cache(cache_key: str, ttl_seconds: int) -> Optional[Any]:
    path = cache_path_for_key(cache_key)
    try:
        if not path.exists():
            log_cache("MISS", cache_key)
            return None
        payload = json.loads(path.read_text(encoding="utf-8"))
        ts = n(payload.get("ts"), 0.0) if isinstance(payload, dict) else 0.0
        if ts <= 0 or time.time() - ts > ttl_seconds:
            log_cache("MISS", cache_key)
            return None
        log_cache("HIT", cache_key)
        return payload.get("data")
    except Exception as exc:
        print(f"[{_cache_timestamp()}] cache read failed key={cache_key}: {exc}")
        log_cache("MISS", cache_key)
        return None


def write_user_cache(cache_key: str, data: Any) -> None:
    try:
        path = cache_path_for_key(cache_key)
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps({"ts": time.time(), "saved_at": _cache_timestamp(), "data": data}, ensure_ascii=False), encoding="utf-8")
        tmp.replace(path)
    except Exception as exc:
        print(f"[{_cache_timestamp()}] cache write failed key={cache_key}: {exc}")


def read_user_cache_stale(cache_key: str) -> Optional[Any]:
    path = cache_path_for_key(cache_key)
    try:
        if not path.exists():
            return None
        payload = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(payload, dict) and "data" in payload:
            return payload.get("data")
    except Exception as exc:
        print(f"[{_cache_timestamp()}] stale cache read failed key={cache_key}: {exc}")
    return None


def _write_user_cache_from_builder(cache_key: str, builder) -> None:
    try:
        data = builder()
        write_user_cache(cache_key, data)
    except Exception as exc:
        print(f"[{_cache_timestamp()}] background cache rebuild failed key={cache_key}: {exc}")


def get_or_set_user_cache(
    response: Response,
    user_id: str,
    endpoint: str,
    ttl_seconds: int,
    builder,
    serve_stale: bool = False,
    refresh_background: bool = False,
) -> Any:
    cache_key = make_user_cache_key(user_id, endpoint)
    cached = read_user_cache(cache_key, ttl_seconds)
    if cached is not None:
        response.headers["X-Cache"] = "HIT"
        return cached
    if serve_stale:
        stale = read_user_cache_stale(cache_key)
        if stale is not None:
            response.headers["X-Cache"] = "STALE"
            if refresh_background:
                threading.Thread(target=_write_user_cache_from_builder, args=(cache_key, builder), daemon=True).start()
            return stale
    data = builder()
    write_user_cache(cache_key, data)
    response.headers["X-Cache"] = "MISS"
    return data


def delete_user_cache_files(user_id: str) -> int:
    prefix = f"cache_{_safe_cache_part(user_id)}_"
    deleted = 0
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    for path in CACHE_DIR.glob(f"{prefix}*.json"):
        try:
            path.unlink()
            deleted += 1
        except Exception as exc:
            print(f"[{_cache_timestamp()}] cache delete failed path={path}: {exc}")
    return deleted


def delete_endpoint_cache(endpoint_contains: str = "") -> int:
    deleted = 0
    needle = _safe_cache_part(endpoint_contains).lower()
    for path in CACHE_DIR.glob("cache_*.json"):
        if needle and needle not in path.stem.lower():
            continue
        try:
            path.unlink()
            deleted += 1
        except Exception as exc:
            print(f"[{_cache_timestamp()}] cache delete failed path={path}: {exc}")
    return deleted


def coin_sort_value(row: Dict[str, Any], sort: str) -> Any:
    if sort == "rank":
        rank = n(row.get("rank"), 999999)
        return rank if rank > 0 else 999999
    if sort == "unlock_value":
        return -first_num(row.get("unlock_value"), row.get("unlock_value_usd"), row.get("next_unlock_usd"), row.get("total_unlock_value_usd"), row.get("total_usd"))
    if sort == "next_unlock":
        d = parse_date(row.get("next_unlock_date") or row.get("next_unlock") or row.get("unlock_date"))
        return d.isoformat() if d else "9999-12-31"
    if sort == "change_24h":
        return -n(row.get("change_24h"), -999999)
    if sort == "pct_unlocking":
        return -first_num(row.get("pct_unlocking"), row.get("unlock_pct"), row.get("unlock_percent"), row.get("unlocked_pct"), row.get("locked_pct"))
    return coin_sort_value(row, "rank")


def build_api_v1_coins_payload(page: int, limit: int, sort: str, search: str) -> Dict[str, Any]:
    page = max(1, min(int(page), 100))
    limit = max(1, min(int(limit), 100))
    sort = sort if sort in {"rank", "unlock_value", "next_unlock", "change_24h", "pct_unlocking"} else "rank"

    # Cache first: never block dashboard/coins while top markets are warming.
    if not cache_get(TOP_MARKETS_CACHE, "rows"):
        print(f"[{_cache_timestamp()}] top market cache empty; queueing background refresh")
        threading.Thread(target=refresh_top_markets_background, kwargs={"force": False}, daemon=True).start()

    base = build_app_rows(APP_TOKEN_LIMIT, allow_network=False)
    rows = list(base.get("all_tokens") or base.get("tokens") or [])[:APP_TOKEN_LIMIT]

    q = low(search)
    if q:
        rows = [r for r in rows if q in low(r.get("symbol")) or q in low(r.get("name"))]
        rows.sort(key=lambda r: coin_sort_value(r, sort))
        data = rows[:50]
        data = apply_cmc_quotes_to_coin_rows(data)
        return {
            "data": data,
            "page": 1,
            "limit": min(50, limit if limit else 50),
            "total": len(rows),
            "has_more": len(rows) > len(data),
            "search": search,
            "sort": sort,
            "pagination_bypassed": True,
        }

    rows.sort(key=lambda r: coin_sort_value(r, sort))
    total = len(rows)
    start = (page - 1) * limit
    end = start + limit
    data = rows[start:end]
    data = apply_cmc_quotes_to_coin_rows(data)
    return {
        "data": data,
        "page": page,
        "limit": limit,
        "total": total,
        "has_more": end < total,
        "search": "",
        "sort": sort,
        "pagination_bypassed": False,
    }


def normalize_fear_greed_item(item: Dict[str, Any]) -> Dict[str, Any]:
    ts_raw = item.get("timestamp")
    try:
        ts_int = int(ts_raw)
        ts_iso = datetime.utcfromtimestamp(ts_int).isoformat() + "Z"
    except Exception:
        ts_iso = s(ts_raw)
    return {
        "value": n(item.get("value"), None),
        "classification": item.get("value_classification") or item.get("classification"),
        "timestamp": ts_raw,
        "timestamp_iso": ts_iso,
        "time_until_update": item.get("time_until_update"),
    }


def _fear_greed_value(item: Optional[Dict[str, Any]]) -> Optional[float]:
    if not isinstance(item, dict):
        return None
    value = n(item.get("value"), math.nan)
    return None if math.isnan(value) else value


def _value_change(now_item: Optional[Dict[str, Any]], old_item: Optional[Dict[str, Any]]) -> Optional[float]:
    now_value = _fear_greed_value(now_item)
    old_value = _fear_greed_value(old_item)
    if now_value is None or old_value is None:
        return None
    return round(now_value - old_value, 2)


def _fear_greed_trend(change_1d: Optional[float], change_7d: Optional[float]) -> Dict[str, Any]:
    if change_1d is None:
        direction = "unknown"
    elif change_1d > 0:
        direction = "up"
    elif change_1d < 0:
        direction = "down"
    else:
        direction = "flat"
    return {
        "direction": direction,
        "value_change_1d": change_1d,
        "value_change_7d": change_7d,
    }


def _fetch_fear_greed_from_network() -> Dict[str, Any]:
    # // API KEY CONFIG
    api_url = FEAR_GREED_API.rstrip("/")
    response = requests.get(api_url, params={"limit": 30}, timeout=EXTERNAL_API_TIMEOUT)
    response.raise_for_status()
    payload = response.json()
    raw_items = payload.get("data") if isinstance(payload, dict) else []
    if not isinstance(raw_items, list) or not raw_items:
        raise ValueError("Fear & Greed response has no data list")

    history = [normalize_fear_greed_item(x) for x in raw_items if isinstance(x, dict)]
    today_item = history[0] if len(history) >= 1 else None
    yesterday_item = history[1] if len(history) >= 2 else None
    last_week_item = history[7] if len(history) >= 8 else (history[-1] if len(history) > 2 else None)

    value_change_1d = _value_change(today_item, yesterday_item)
    value_change_7d = _value_change(today_item, last_week_item)

    return {
        "error": False,
        "today": today_item,
        "yesterday": yesterday_item,
        "last_week": last_week_item,
        "history": history[:30],
        "trend": _fear_greed_trend(value_change_1d, value_change_7d),
        "value_change_1d": value_change_1d,
        "value_change_7d": value_change_7d,
        # Backward-compatible fields used by the existing dashboard.
        "value": (today_item or {}).get("value"),
        "classification": (today_item or {}).get("classification"),
        "timestamp": (today_item or {}).get("timestamp"),
    }


def _refresh_fear_greed_memory_cache() -> None:
    try:
        data = _fetch_fear_greed_from_network()
        cache_set(MARKET_CACHE, "fear_greed_payload", {"ts": time.time(), "data": data})
    except Exception as exc:
        print(f"[{_cache_timestamp()}] fear-greed background refresh failed: {exc}")


def fetch_fear_greed_payload() -> Dict[str, Any]:
    cache_key = "fear_greed_payload"
    now = time.time()
    cached = cache_get(MARKET_CACHE, cache_key)
    if isinstance(cached, dict) and isinstance(cached.get("data"), dict):
        age = now - n(cached.get("ts"), 0.0)
        if age < FEAR_GREED_TTL:
            return copy.deepcopy(cached["data"])
        print(f"[{_cache_timestamp()}] fear-greed cache stale; serving stale and refreshing in background")
        threading.Thread(target=_refresh_fear_greed_memory_cache, daemon=True).start()
        return copy.deepcopy(cached["data"])

    try:
        data = _fetch_fear_greed_from_network()
        cache_set(MARKET_CACHE, cache_key, {"ts": now, "data": data})
        return data
    except Exception as exc:
        print(f"[{_cache_timestamp()}] fear-greed source unavailable: {exc}")
        cached = cache_get(MARKET_CACHE, cache_key)
        if isinstance(cached, dict) and isinstance(cached.get("data"), dict):
            return copy.deepcopy(cached["data"])
        return {
            "error": False,
            "data": None,
            "message": "source unavailable",
            "today": None,
            "yesterday": None,
            "last_week": None,
            "history": [],
            "trend": {"direction": "unknown", "value_change_1d": None, "value_change_7d": None},
            "value_change_1d": None,
            "value_change_7d": None,
            "value": None,
            "classification": None,
            "timestamp": None,
        }


def classify_news_sentiment(title: str) -> str:
    text = low(title)
    bullish_words = [
        "surge", "rally", "jumps", "soars", "breakout", "bull", "bullish", "green", "gains",
        "record", "ath", "approval", "inflow", "accumulat", "buy", "rise", "up"
    ]
    bearish_words = [
        "crash", "plunge", "dump", "falls", "drop", "red", "bear", "bearish", "hack", "exploit",
        "lawsuit", "ban", "outflow", "selloff", "liquidation", "fraud", "down", "slump"
    ]
    if any(w in text for w in bullish_words) and not any(w in text for w in bearish_words):
        return "bullish"
    if any(w in text for w in bearish_words) and not any(w in text for w in bullish_words):
        return "bearish"
    return "neutral"


def classify_news_category(title: str, requested: str = "all") -> str:
    if requested and requested != "all":
        return requested
    text = low(title)
    if any(w in text for w in ["bitcoin", "btc"]):
        return "btc"
    if any(w in text for w in ["ethereum", "ether", "eth"]):
        return "eth"
    if any(w in text for w in ["defi", "decentralized finance", "dex", "lending protocol"]):
        return "defi"
    if any(w in text for w in ["unlock", "vesting", "cliff", "token release"]):
        return "unlocks"
    return "all"


def article_matches_category(article: Dict[str, Any], category: str) -> bool:
    if category == "all":
        return True
    text = low(" ".join([s(article.get("title")), s(article.get("summary")), s(article.get("category"))]))
    mapping = {
        "btc": ["bitcoin", "btc"],
        "eth": ["ethereum", "ether", "eth"],
        "defi": ["defi", "decentralized finance", "dex", "protocol", "lending"],
        "unlocks": ["unlock", "unlocks", "vesting", "cliff", "token release"],
    }
    return any(w in text for w in mapping.get(category, []))


def raw_article_list(payload: Any) -> List[Dict[str, Any]]:
    if isinstance(payload, list):
        return [x for x in payload if isinstance(x, dict)]
    if not isinstance(payload, dict):
        return []
    for key_name in ["data", "results", "articles", "news", "items"]:
        if isinstance(payload.get(key_name), list):
            return [x for x in payload[key_name] if isinstance(x, dict)]
    return []


def clean_news_text(value: Any) -> str:
    text_value = html.unescape(s(value))
    text_value = re.sub(r"<[^>]+>", " ", text_value)
    text_value = re.sub(r"\s+", " ", text_value)
    return text_value.strip()


def normalize_news_article(item: Dict[str, Any], requested_category: str) -> Dict[str, Any]:
    title = clean_news_text(item.get("title") or item.get("name") or item.get("headline"))
    summary = clean_news_text(item.get("summary") or item.get("description") or item.get("content") or item.get("snippet"))
    body = clean_news_text(item.get("body") or item.get("full_text") or item.get("content") or item.get("description") or summary)
    url = s(item.get("url") or item.get("link") or item.get("article_url") or item.get("source_url"))
    source_raw = item.get("source") or item.get("source_name") or item.get("source_id") or item.get("creator") or item.get("domain") or "crypto"
    if isinstance(source_raw, dict):
        source_raw = source_raw.get("name") or source_raw.get("id") or source_raw.get("url") or "crypto"
    published = s(item.get("published_at") or item.get("posted_at") or item.get("publishedAt") or item.get("pubDate") or item.get("date") or item.get("created_at"))
    source = s(source_raw)
    image = s(item.get("image_url") or item.get("image") or item.get("thumbnail") or item.get("urlToImage"))
    article_id = s(item.get("id") or item.get("article_id"))
    if not article_id:
        article_id = hashlib.sha1(f"{title}|{url}|{published}".encode("utf-8", errors="ignore")).hexdigest()[:16]

    return {
        "id": article_id,
        "title": title,
        "summary": summary,
        "body": body or summary,
        "source": source,
        "source_url": url,
        "url": url,  # internal/backward-compatible copy; list response hides this.
        "published_at": published,
        "sentiment": classify_news_sentiment(title),
        "category": classify_news_category(title, requested_category),
        "image": image,
        "image_url": image,
        "source_logo": s(item.get("source_logo") or item.get("image") or item.get("thumbnail")),
        "related_coin_ids": item.get("related_coin_ids") if isinstance(item.get("related_coin_ids"), list) else [],
        "related_coins": item.get("related_coins") if isinstance(item.get("related_coins"), list) else [],
    }


def infer_related_coins(article: Dict[str, Any], limit: int = 6) -> List[Dict[str, Any]]:
    existing = article.get("related_coins")
    if isinstance(existing, list) and existing:
        return existing[:limit]

    text_value = low(" ".join([s(article.get("title")), s(article.get("summary")), s(article.get("body"))]))
    candidates = [
        ("bitcoin", "BTC", "bitcoin"),
        ("ethereum", "ETH", "ethereum"),
        ("solana", "SOL", "solana"),
        ("xrp", "XRP", "ripple"),
        ("bnb", "BNB", "binancecoin"),
        ("cardano", "ADA", "cardano"),
        ("dogecoin", "DOGE", "dogecoin"),
        ("tron", "TRX", "tron"),
    ]
    out: List[Dict[str, Any]] = []
    seen = set()
    for name, symbol, coin_id in candidates:
        if name in text_value or f"${symbol.lower()}" in text_value or re.search(rf"\b{re.escape(symbol.lower())}\b", text_value):
            if coin_id not in seen:
                out.append({"id": coin_id, "coingecko_id": coin_id, "symbol": symbol, "name": name.title()})
                seen.add(coin_id)
        if len(out) >= limit:
            break
    return out


def cache_news_article(article: Dict[str, Any]) -> None:
    article_id = s(article.get("id"))
    if article_id:
        NEWS_ARTICLE_CACHE[article_id] = article


def news_list_item(article: Dict[str, Any]) -> Dict[str, Any]:
    article_id = s(article.get("id"))
    return {
        "id": article_id,
        "title": article.get("title"),
        "summary": article.get("summary"),
        "source": article.get("source"),
        "image": article.get("image") or article.get("image_url"),
        "published_at": article.get("published_at"),
        "category": article.get("category"),
        "sentiment": article.get("sentiment"),
        "detail_endpoint": f"/api/v1/news/{quote_plus(article_id)}",
        "has_source_url": bool(article.get("source_url") or article.get("url")),
    }


def news_detail_item(article: Dict[str, Any]) -> Dict[str, Any]:
    source_url = article.get("source_url") or article.get("url")
    return {
        "id": article.get("id"),
        "title": article.get("title"),
        "summary": article.get("summary"),
        "body": article.get("body") or article.get("summary"),
        "image": article.get("image") or article.get("image_url"),
        "source": article.get("source"),
        "source_url": source_url,
        "published_at": article.get("published_at"),
        "category": article.get("category"),
        "sentiment": article.get("sentiment"),
        "related_coins": infer_related_coins(article),
        "source_button": {
            "enabled": bool(source_url),
            "label": "Read full source",
            "url": source_url,
        },
    }


def fetch_news_from_primary(category: str, limit: int) -> List[Dict[str, Any]]:
    # // API KEY CONFIG
    api_url = NEWS_PRIMARY_API
    response = requests.get(api_url, params={"limit": limit, "category": category}, timeout=EXTERNAL_API_TIMEOUT)
    response.raise_for_status()
    return [normalize_news_article(x, category) for x in raw_article_list(response.json())]


def fetch_news_from_fallback(category: str, limit: int) -> List[Dict[str, Any]]:
    if not NEWS_API_KEY:
        return []
    query_map = {
        "all": "crypto",
        "btc": "bitcoin OR btc",
        "eth": "ethereum OR eth",
        "defi": "crypto defi",
        "unlocks": "crypto token unlock vesting",
    }
    # // API KEY CONFIG
    api_url = "https://newsdata.io/api/1/news"
    # // API KEY CONFIG
    params = {
        "apikey": NEWS_API_KEY,
        "category": "business",
        "q": query_map.get(category, "crypto"),
        "language": "en",
        "size": min(max(limit, 1), 50),
    }
    response = requests.get(api_url, params=params, timeout=EXTERNAL_API_TIMEOUT)
    response.raise_for_status()
    return [normalize_news_article(x, category) for x in raw_article_list(response.json())]


def normalize_coingecko_news_article(item: Dict[str, Any], requested_category: str) -> Dict[str, Any]:
    row = normalize_news_article(
        {
            "title": item.get("title"),
            "summary": item.get("description") or item.get("summary") or item.get("type"),
            "url": item.get("url"),
            "source": item.get("source_name") or "CoinGecko",
            "published_at": item.get("posted_at") or item.get("published_at"),
            "id": item.get("id"),
        },
        requested_category,
    )
    row["image_url"] = s(item.get("image"))
    row["source_logo"] = s(item.get("image"))
    row["related_coin_ids"] = item.get("related_coin_ids") if isinstance(item.get("related_coin_ids"), list) else []
    return row


def fetch_news_from_coingecko(category: str, limit: int) -> List[Dict[str, Any]]:
    """CoinGecko /news fallback. Requires a CoinGecko API key/plan that supports news."""
    if not (COINGECKO_PRO_API_KEY or COINGECKO_DEMO_API_KEY):
        return []

    # // API KEY CONFIG
    api_url = COINGECKO_NEWS_API
    params: Dict[str, Any] = {
        "page": 1,
        "per_page": min(max(limit, 1), 20),
        "language": "en",
        "type": "news",
    }
    if category == "btc":
        params["coin_id"] = "bitcoin"
    elif category == "eth":
        params["coin_id"] = "ethereum"

    headers = {"accept": "application/json"}
    if COINGECKO_PRO_API_KEY:
        headers["x-cg-pro-api-key"] = COINGECKO_PRO_API_KEY
    elif COINGECKO_DEMO_API_KEY:
        headers["x-cg-demo-api-key"] = COINGECKO_DEMO_API_KEY

    response = requests.get(api_url, params=params, headers=headers, timeout=EXTERNAL_API_TIMEOUT)
    response.raise_for_status()
    payload = response.json()
    articles = raw_article_list(payload)
    if isinstance(payload, list):
        articles = [x for x in payload if isinstance(x, dict)]
    return [normalize_coingecko_news_article(x, category) for x in articles]


def rss_sources_for_category(category: str) -> List[Tuple[str, str]]:
    """No-key RSS fallback sources.

    Important: we intentionally fetch every source before trimming to `limit`.
    This prevents CoinDesk from filling the first 20 rows by itself and gives
    the app a mixed feed from multiple publishers.
    """
    # // API KEY CONFIG
    base = [
        ("CoinDesk", "https://www.coindesk.com/arc/outboundfeeds/rss/?outputType=xml"),
        ("Cointelegraph", "https://cointelegraph.com/rss"),
        ("Decrypt", "https://decrypt.co/feed"),
        ("The Block", "https://www.theblock.co/rss.xml"),
        ("CryptoSlate", "https://cryptoslate.com/feed/"),
        ("Bitcoin Magazine", "https://bitcoinmagazine.com/.rss/full/"),
    ]

    if category == "btc":
        return [
            ("CoinDesk", "https://www.coindesk.com/arc/outboundfeeds/rss/?outputType=xml"),
            ("Cointelegraph", "https://cointelegraph.com/rss"),
            ("Decrypt", "https://decrypt.co/feed"),
            ("The Block", "https://www.theblock.co/rss.xml"),
            ("CryptoSlate", "https://cryptoslate.com/feed/"),
            ("Bitcoin Magazine", "https://bitcoinmagazine.com/.rss/full/"),
        ]

    if category == "defi":
        return [
            ("CoinDesk", "https://www.coindesk.com/arc/outboundfeeds/rss/?outputType=xml"),
            ("Cointelegraph", "https://cointelegraph.com/rss"),
            ("Decrypt", "https://decrypt.co/feed"),
            ("The Block", "https://www.theblock.co/rss.xml"),
            ("CryptoSlate", "https://cryptoslate.com/feed/"),
        ]

    return base


def parse_rss_datetime(value: str) -> str:
    try:
        dt = parsedate_to_datetime(value)
        return dt.isoformat()
    except Exception:
        return s(value)


def _rss_datetime_sort_value(value: Any) -> float:
    text = s(value)
    if not text:
        return 0.0
    try:
        return parsedate_to_datetime(text).timestamp()
    except Exception:
        pass
    try:
        return datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp()
    except Exception:
        return 0.0


def _rss_child_text(item: ET.Element, names: List[str]) -> str:
    for name in names:
        found = item.find(name)
        if found is not None and s(found.text):
            return s(found.text)
        found = item.find(f".//{{*}}{name}")
        if found is not None and s(found.text):
            return s(found.text)
    return ""


def _rss_link(item: ET.Element) -> str:
    direct = _rss_child_text(item, ["link"])
    if direct.startswith("http"):
        return direct
    for link_node in item.findall(".//{*}link"):
        href = s(link_node.attrib.get("href"))
        if href.startswith("http"):
            return href
        text = s(link_node.text)
        if text.startswith("http"):
            return text
    return direct


def _rss_image(item: ET.Element) -> str:
    for node in item.iter():
        tag = str(node.tag).lower()
        if tag.endswith("thumbnail") or tag.endswith("content") or tag.endswith("image"):
            url = s(node.attrib.get("url") or node.attrib.get("href") or node.text)
            if url.startswith("http"):
                return url
        enclosure = s(node.attrib.get("url"))
        if tag.endswith("enclosure") and enclosure.startswith("http"):
            return enclosure
    return ""


def fetch_news_from_rss(category: str, limit: int) -> List[Dict[str, Any]]:
    if not ENABLE_RSS_NEWS_FALLBACK:
        return []

    limit = max(1, min(int(limit), 50))
    articles: List[Dict[str, Any]] = []
    keyword_map = {
        "all": [],
        "btc": ["bitcoin", "btc"],
        "eth": ["ethereum", "ether", "eth"],
        "defi": ["defi", "decentralized", "dex", "protocol", "lending", "yield"],
        "unlocks": ["unlock", "unlocks", "vesting", "cliff", "token release", "token unlock"],
    }
    keywords = keyword_map.get(category, [])

    for source_name, feed_url in rss_sources_for_category(category):
        try:
            response = requests.get(
                feed_url,
                timeout=EXTERNAL_API_TIMEOUT,
                headers={"User-Agent": "TokenUnlockTracker/1.0 (+https://joinshah.com)"},
            )
            response.raise_for_status()
            root = ET.fromstring(response.content)

            rss_items = list(root.findall(".//item"))
            atom_items = list(root.findall(".//{*}entry"))
            feed_items = rss_items if rss_items else atom_items

            per_source_count = 0
            for item in feed_items:
                title = _rss_child_text(item, ["title"])
                link = _rss_link(item)
                desc = _rss_child_text(item, ["description", "summary", "content", "encoded"])
                pub_raw = _rss_child_text(item, ["pubDate", "published", "updated", "dc:date"])
                pub = parse_rss_datetime(pub_raw)
                image = _rss_image(item)
                haystack = low(f"{title} {desc}")
                if not title or not link:
                    continue
                if keywords and not any(k in haystack for k in keywords):
                    continue

                articles.append(
                    normalize_news_article(
                        {
                            "title": title,
                            "summary": desc,
                            "url": link,
                            "source": source_name,
                            "published_at": pub,
                            "image_url": image,
                            "thumbnail": image,
                        },
                        category,
                    )
                )
                per_source_count += 1
                if per_source_count >= max(5, min(limit, 10)):
                    break
        except Exception as exc:
            print(f"[{_cache_timestamp()}] RSS news unavailable from {source_name}: {exc}")
            continue

    seen = set()
    unique_articles: List[Dict[str, Any]] = []
    for article in articles:
        dedupe_key = low(article.get("url") or article.get("title") or article.get("id"))
        if not dedupe_key or dedupe_key in seen:
            continue
        seen.add(dedupe_key)
        unique_articles.append(article)

    unique_articles.sort(key=lambda a: _rss_datetime_sort_value(a.get("published_at")), reverse=True)
    return unique_articles[:limit]


def _fetch_crypto_news_payload_network(category: str = "all", limit: int = 20) -> Dict[str, Any]:
    category = category if category in {"all", "btc", "eth", "defi", "unlocks"} else "all"
    limit = max(1, min(int(limit), 50))
    articles: List[Dict[str, Any]] = []

    try:
        articles = fetch_news_from_primary(category, limit)
    except Exception as exc:
        print(f"[{_cache_timestamp()}] primary crypto news unavailable: {exc}")

    if not articles:
        try:
            articles = fetch_news_from_coingecko(category, limit)
        except Exception as exc:
            print(f"[{_cache_timestamp()}] CoinGecko crypto news unavailable: {exc}")

    if not articles:
        try:
            articles = fetch_news_from_fallback(category, limit)
        except Exception as exc:
            print(f"[{_cache_timestamp()}] NewsData fallback crypto news unavailable: {exc}")

    if not articles:
        try:
            articles = fetch_news_from_rss(category, limit)
        except Exception as exc:
            print(f"[{_cache_timestamp()}] RSS fallback crypto news unavailable: {exc}")

    filtered: List[Dict[str, Any]] = []
    seen = set()
    for article in articles:
        if not article.get("title"):
            continue
        if not article_matches_category(article, category):
            continue
        dedupe_key = article.get("url") or article.get("id") or article.get("title")
        if dedupe_key in seen:
            continue
        seen.add(dedupe_key)
        filtered.append(article)
        if len(filtered) >= limit:
            break

    if not filtered:
        return {"error": False, "data": None, "message": "source unavailable"}

    for article in filtered:
        cache_news_article(article)

    return {
        "data": [news_list_item(article) for article in filtered],
        "count": len(filtered),
        "category": category,
        "detail_flow": "Open detail_endpoint first. Show source_url only inside /api/v1/news/{id}.",
    }


def _refresh_crypto_news_memory_cache(category: str = "all", limit: int = 20, cache_key: str = "") -> None:
    try:
        data = _fetch_crypto_news_payload_network(category, limit)
        if data and data.get("data") is not None:
            cache_set(MARKET_CACHE, cache_key or f"news_payload_{category}_{limit}", {"ts": time.time(), "data": data})
    except Exception as exc:
        print(f"[{_cache_timestamp()}] crypto news background refresh failed: {exc}")


def fetch_crypto_news_payload(category: str = "all", limit: int = 20) -> Dict[str, Any]:
    category = category if category in {"all", "btc", "eth", "defi", "unlocks"} else "all"
    limit = max(1, min(int(limit), 50))
    cache_key = f"news_payload_{category}_{limit}"
    now = time.time()
    cached = cache_get(MARKET_CACHE, cache_key)
    if isinstance(cached, dict) and isinstance(cached.get("data"), dict):
        age = now - n(cached.get("ts"), 0.0)
        if age < NEWS_TTL:
            payload = copy.deepcopy(cached["data"])
            for item in payload.get("data") or []:
                article_id = s(item.get("id"))
                if article_id and article_id in NEWS_ARTICLE_CACHE:
                    continue
            return payload
        print(f"[{_cache_timestamp()}] news cache stale; serving stale and refreshing in background")
        threading.Thread(target=_refresh_crypto_news_memory_cache, args=(category, limit, cache_key), daemon=True).start()
        return copy.deepcopy(cached["data"])

    data = _fetch_crypto_news_payload_network(category, limit)
    if data and data.get("data") is not None:
        cache_set(MARKET_CACHE, cache_key, {"ts": now, "data": data})
    return data


def api_v1_unlock_type(event: Dict[str, Any]) -> str:
    text = low(" ".join([s(event.get("type")), s(event.get("unlock_type")), s(event.get("event_type")), s(event.get("vesting_type")), s(event.get("title")), s(event.get("name"))]))
    return "linear" if "linear" in text else "cliff"


def build_api_v1_unlocks_summary_payload() -> Dict[str, Any]:
    windows = unlock_windows_data()
    today_events = sorted(windows.get("today", {}).get("events") or [], key=lambda e: n(e.get("total_usd")), reverse=True)
    top_today = []
    for event in today_events[:5]:
        token_obj = event.get("token") if isinstance(event.get("token"), dict) else {}
        top_today.append({
            "symbol": token_obj.get("symbol") or event.get("symbol"),
            "name": token_obj.get("name") or event.get("name"),
            "type": api_v1_unlock_type(event),
            "usd_value": n(event.get("total_usd")),
            "logo_url": token_obj.get("logo") or token_obj.get("image") or event.get("logo") or event.get("image"),
        })
    return {
        "today_total_usd": n(windows.get("today", {}).get("total_value_usd")),
        "week_total_usd": n(windows.get("seven_days", {}).get("total_value_usd")),
        "month_total_usd": n(windows.get("thirty_days", {}).get("total_value_usd")),
        "top_today": top_today,
    }


@app.get("/api/v1/coins")
def api_v1_coins(
    response: Response,
    page: int = Query(1, ge=1, le=100),
    limit: int = Query(10, ge=1, le=100),
    sort: str = Query("rank", pattern="^(rank|unlock_value|next_unlock|change_24h|pct_unlocking)$"),
    search: str = Query(""),
    user_id: str = Query("default"),
):
    endpoint = f"coins_page{page}_limit{limit}_sort{sort}_search{search or 'none'}"
    data = get_or_set_user_cache(
        response,
        user_id,
        endpoint,
        COINS_DATA_TTL,
        lambda: build_api_v1_coins_payload(page, limit, sort, search),
    )
    response.headers["Cache-Control"] = "public, max-age=60"
    return data


@app.get("/api/v1/fear-greed")
def api_v1_fear_greed(response: Response, user_id: str = Query("default")):
    return get_or_set_user_cache(response, user_id, "fear_greed", FEAR_GREED_TTL, fetch_fear_greed_payload)


@app.get("/api/v1/news")
def api_v1_news(
    response: Response,
    category: str = Query("all", pattern="^(all|btc|eth|defi|unlocks)$"),
    limit: int = Query(20, ge=1, le=50),
    user_id: str = Query("default"),
):
    endpoint = f"news_{category}_limit{limit}"
    return get_or_set_user_cache(response, user_id, endpoint, NEWS_TTL, lambda: fetch_crypto_news_payload(category, limit))


def fetch_news_detail_payload(article_id: str, category: str = "all") -> Dict[str, Any]:
    article_id = s(article_id)
    article = NEWS_ARTICLE_CACHE.get(article_id)
    if article:
        return news_detail_item(article)

    # If the list came from a file/user cache, memory may not contain the article.
    # Refresh a small feed and rebuild NEWS_ARTICLE_CACHE before failing.
    categories = uniq([category, "all", "btc", "eth", "defi", "unlocks"])
    for cat in categories:
        try:
            fetch_crypto_news_payload(cat, 50)
            article = NEWS_ARTICLE_CACHE.get(article_id)
            if article:
                return news_detail_item(article)
        except Exception as exc:
            print(f"[{_cache_timestamp()}] news detail lookup failed category={cat}: {exc}")

    raise HTTPException(status_code=404, detail="News article not found or expired. Refresh the news list and try again.")


@app.get("/api/v1/news/{article_id}")
def api_v1_news_detail(
    article_id: str,
    response: Response,
    category: str = Query("all", pattern="^(all|btc|eth|defi|unlocks)$"),
    user_id: str = Query("default"),
):
    endpoint = f"news_detail_{article_id}_{category}"
    return get_or_set_user_cache(response, user_id, endpoint, NEWS_TTL, lambda: fetch_news_detail_payload(article_id, category))


@app.get("/news/{article_id}")
def news_detail_legacy(
    article_id: str,
    category: str = Query("all", pattern="^(all|btc|eth|defi|unlocks)$"),
):
    return fetch_news_detail_payload(article_id, category)


@app.get("/api/v1/unlocks-summary")
def api_v1_unlocks_summary(response: Response, user_id: str = Query("default")):
    return get_or_set_user_cache(response, user_id, "unlocks_summary", UNLOCK_SUMMARY_TTL, build_api_v1_unlocks_summary_payload)

@app.get("/api/v1/unlocks")
def api_v1_unlocks(
    range: str = Query("today", pattern="^(today|7d|30d|all)$"),
    page: int = Query(1, ge=1),
    limit: int = Query(10, ge=1, le=100),
):
    """Lazy unlock loading for Flutter buttons: Today, 7D, 30D, All.

    This replaces the heavy calendar-first screen. It returns only one page so
    the app can load section-by-section and keep the UI fast.
    """
    if range == "today":
        days = 0
        collect_limit = 200
        today_cache_key = "unlocks_today"
        now = time.time()
        cached_today = cache_get(EVENTS_CACHE, today_cache_key)
        if isinstance(cached_today, dict) and now - n(cached_today.get("ts"), 0.0) < 300:
            evs = cached_today.get("data") or []
        else:
            evs = collect_events(days, limit=collect_limit, use_cache=True)
            cache_set(EVENTS_CACHE, today_cache_key, {"ts": now, "data": evs})
    elif range == "7d":
        days = 7
        collect_limit = 500
        evs = collect_events(days, limit=collect_limit, use_cache=True)
    elif range == "30d":
        days = 30
        collect_limit = 2000
        evs = collect_events(days, limit=collect_limit, use_cache=True)
    else:
        days = 3650
        collect_limit = 50000
        evs = collect_events(days, limit=collect_limit, use_cache=True)

    # Keep calendar tabs distinct and fast:
    # - today = only today's events
    # - 7d/30d = tomorrow onward, so page 1 does not duplicate Today
    # - all remains supported for backward compatibility, but Flutter no longer shows it.
    filtered: List[Dict[str, Any]] = []
    for e in evs:
        ed = parse_date(e.get("date") or e.get("unlock_date"))
        if not ed:
            continue
        diff = (ed - today_date()).days
        if range == "today" and diff == 0:
            filtered.append(e)
        elif range == "7d" and 1 <= diff <= 7:
            filtered.append(e)
        elif range == "30d" and 1 <= diff <= 30:
            filtered.append(e)
        elif range == "all":
            filtered.append(e)
    evs = sorted(filtered, key=lambda e: (parse_date(e.get("date") or e.get("unlock_date")) or date.max, -n(e.get("total_usd"))))
    total = len(evs)
    start = (page - 1) * limit
    end = start + limit
    page_events = evs[start:end]
    return {
        "range": range,
        "page": page,
        "limit": limit,
        "total": total,
        "has_more": end < total,
        "data": page_events,
        "items": page_events,
        "buttons": ["today", "7d", "30d"],
        "lazy_loading": True,
    }


@app.get("/api/v1/dashboard")
def api_v1_dashboard(
    response: Response,
    user_id: str = Query("default"),
    news_category: str = Query("all", pattern="^(all|btc|eth|defi|unlocks)$"),
    news_limit: int = Query(10, ge=1, le=50),
):
    def build_dashboard_payload() -> Dict[str, Any]:
        with ThreadPoolExecutor(max_workers=3) as executor:
            futures = {
                "coins": executor.submit(build_api_v1_coins_payload, 1, 10, "rank", ""),
                "fear_greed": executor.submit(fetch_fear_greed_payload),
                "news": executor.submit(fetch_crypto_news_payload, news_category, news_limit),
            }
            out: Dict[str, Any] = {}
            for name, future in futures.items():
                try:
                    out[name] = future.result(timeout=EXTERNAL_API_TIMEOUT + 2)
                except Exception as exc:
                    print(f"[{_cache_timestamp()}] dashboard component failed {name}: {exc}")
                    out[name] = {"error": False, "data": None, "message": "source unavailable"}
        return {
            "coins": out.get("coins"),
            "fear_greed": out.get("fear_greed"),
            "news": out.get("news"),
            "refresh_state": REFRESH_STATE,
        }

    return get_or_set_user_cache(
        response,
        user_id,
        f"dashboard_news{news_category}_limit{news_limit}",
        DASHBOARD_TTL,
        build_dashboard_payload,
        serve_stale=True,
        refresh_background=True,
    )


def clear_market_cache_for_top_coin_keys(limit: int = 10) -> int:
    rows = list(cache_get(TOP_MARKETS_CACHE, "rows") or [])[: max(1, min(int(limit), APP_TOKEN_LIMIT))]
    keys_to_delete = set()
    for row in rows:
        if not isinstance(row, dict):
            continue
        for x in [row.get("id"), row.get("coingecko_id"), row.get("cmc_id"), row.get("cmc_slug"), row.get("symbol"), row.get("name")]:
            k = key(x)
            if k:
                keys_to_delete.add(k)
            raw = s(x)
            if raw:
                keys_to_delete.add(raw)
    for cache_key in cache_keys(MARKET_CACHE):
        if cache_key.startswith("cmc_quotes_"):
            keys_to_delete.add(cache_key)
    deleted = 0
    for cache_key in keys_to_delete:
        if cache_pop(MARKET_CACHE, cache_key, None) is not None:
            deleted += 1
    _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
    return deleted


@app.post("/api/v1/dashboard/refresh")
def api_v1_dashboard_refresh(background_tasks: BackgroundTasks):
    clear_market_cache_for_top_coin_keys(10)
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
    cache_update(TOP_MARKETS_CACHE, {"ts": 0.0, "rows": []})
    clear_fast_indexes(clear_market_index=True)
    delete_endpoint_cache("dashboard")
    background_tasks.add_task(refresh_top_markets_background, True)
    return {"ok": True, "message": "Dashboard refresh queued"}


def clear_token_detail_cache(token_id: str) -> None:
    ident = key(token_id)
    aliases = {ident, low(token_id), s(token_id).upper()}
    existing = top_market_by_identifier(token_id)
    if existing:
        for x in [existing.get("id"), existing.get("coingecko_id"), existing.get("cmc_id"), existing.get("cmc_slug"), existing.get("symbol"), existing.get("name")]:
            if key(x):
                aliases.add(key(x))
            if s(x):
                aliases.add(s(x))
    for cache_key in cache_keys(DETAIL_CACHE):
        ck = low(cache_key)
        if any(a and low(a) in ck for a in aliases):
            cache_pop(DETAIL_CACHE, cache_key, None)
    for cache_key in cache_keys(MARKET_CACHE):
        ck = low(cache_key)
        if any(a and low(a) == ck for a in aliases):
            cache_pop(MARKET_CACHE, cache_key, None)


@app.get("/api/v1/token/{token_id}/refresh")
def api_v1_token_refresh(token_id: str):
    clear_token_detail_cache(token_id)
    mr = live_cmc_token_lookup(token_id, force=True) or refresh_single_market(token_id) or top_market_by_identifier(token_id)
    if mr:
        try:
            build_detail(token_id, market_row=mr)
        except Exception as exc:
            print(f"[{_cache_timestamp()}] token refresh detail rebuild failed token={token_id}: {exc}")
    return {"ok": True, "token_id": token_id}


@app.delete("/api/v1/cache")
def api_v1_delete_cache(user_id: str = Query(...)):
    deleted = delete_user_cache_files(user_id)
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
    UNLOCK_WINDOWS_CACHE.update({"ts": 0.0, "date": "", "data": None})
    cache_clear(SEARCH_CACHE)
    NEWS_ARTICLE_CACHE.clear()
    APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
    return {"ok": True, "user_id": user_id, "deleted_cache_files": deleted}


@app.post("/api/v1/refresh/prices")
def api_v1_refresh_prices(
    background_tasks: BackgroundTasks,
    wait: bool = Query(False),
    force: bool = Query(True),
):
    deleted_coin_caches = delete_endpoint_cache("coins")
    deleted_dashboard_caches = delete_endpoint_cache("dashboard")
    cache_clear(MARKET_CACHE)
    cache_clear(DETAIL_CACHE)
    cache_clear(EVENTS_CACHE)
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
    UNLOCK_WINDOWS_CACHE.update({"ts": 0.0, "date": "", "data": None})
    APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
    _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})

    if wait:
        refresh_top_markets_background(force=force)
    else:
        background_tasks.add_task(refresh_top_markets_background, force)

    return {
        "ok": True,
        "message": "Price refresh finished" if wait else "Price refresh queued",
        "force": force,
        "network_skipped": False,
        "deleted_coin_cache_files": deleted_coin_caches,
        "deleted_dashboard_cache_files": deleted_dashboard_caches,
        "top_market_count": len(cache_get(TOP_MARKETS_CACHE, "rows") or []),
        "refresh_state": REFRESH_STATE,
    }


def register_api_v1_legacy_aliases() -> None:
    """Expose existing legacy endpoints under /api/v1 without changing handlers."""
    existing_route_methods = set()
    for existing in app.routes:
        if isinstance(existing, APIRoute):
            for method in existing.methods:
                if method not in {"HEAD", "OPTIONS"}:
                    existing_route_methods.add((existing.path, method))

    for route in list(app.routes):
        if not isinstance(route, APIRoute):
            continue
        if route.path.startswith("/api/v1"):
            continue
        if route.path in {"/openapi.json", "/docs", "/docs/oauth2-redirect", "/redoc"}:
            continue
        prefixed_path = "/api/v1" + (route.path if route.path.startswith("/") else f"/{route.path}")
        methods = sorted([
            method for method in route.methods
            if method not in {"HEAD", "OPTIONS"} and (prefixed_path, method) not in existing_route_methods
        ])
        if not methods:
            continue
        app.add_api_route(
            prefixed_path,
            route.endpoint,
            methods=methods,
            name=f"api_v1_{route.name}",
            include_in_schema=False,
        )
        for method in methods:
            existing_route_methods.add((prefixed_path, method))


register_api_v1_legacy_aliases()


if __name__ == "__main__":
    # Run directly with: python app_v67_fast_pages_backend.py
    # For reload during development, use: uvicorn app_v67_fast_pages_backend:app --reload --host 127.0.0.1 --port 8000
    uvicorn.run(app, host="0.0.0.0", port=int(os.getenv("PORT", "8000")))
