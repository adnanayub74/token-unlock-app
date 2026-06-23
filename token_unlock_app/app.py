import copy
import json
import math
import os
import time
import threading
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import date, datetime, timedelta
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import requests
import uvicorn
from fastapi import BackgroundTasks, FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel


# ============================================================
# CONFIG
# ============================================================

APP_VERSION = "6.9.0-ultra-fast-cache-first"
APP_TODAY_OVERRIDE = os.getenv("APP_TODAY", "").strip()  # optional: YYYY-MM-DD
APP_TOKEN_LIMIT = 1000

PRICE_TTL = int(os.getenv("PRICE_TTL", "300"))  # 5 minutes live price cache, safer for CoinGecko free limits
TOP_TTL = int(os.getenv("TOP_TTL", "900"))      # 15 minutes top-1000 cache to avoid 429 and slow UI
CHART_TTL = int(os.getenv("CHART_TTL", "300"))
DASHBOARD_TTL = int(os.getenv("DASHBOARD_TTL", "600"))

COINGECKO_TIMEOUT = int(os.getenv("COINGECKO_TIMEOUT", "5"))
DEFAULT_EVENT_LIMIT = int(os.getenv("DEFAULT_EVENT_LIMIT", "10"))
PAGE_DEFAULT_SIZE = int(os.getenv("PAGE_DEFAULT_SIZE", "50"))
PRICE_MAP_TTL = int(os.getenv("PRICE_MAP_TTL", "5"))
AUTO_PRICE_REFRESH = os.getenv("AUTO_PRICE_REFRESH", "false").strip().lower() in {"1", "true", "yes", "on"}

# Startup fetch mode:
# skip       = do not fetch CoinGecko top 1000 on startup
# background = start API immediately, fetch top 1000 in a background thread
# blocking   = fetch top 1000 before API becomes ready
STARTUP_FETCH_MODE = os.getenv("STARTUP_FETCH_MODE", "skip").strip().lower()
if STARTUP_FETCH_MODE not in {"skip", "background", "blocking"}:
    STARTUP_FETCH_MODE = "background"

# Search cache can live longer than price cache because it is mainly identity/list data.
SEARCH_TTL = int(os.getenv("SEARCH_TTL", "3600"))

BASE_DIR = Path(__file__).resolve().parent
COINGECKO_DEMO_API_KEY = os.getenv("COINGECKO_DEMO_API_KEY", "").strip()
COINGECKO_PRO_API_KEY = os.getenv("COINGECKO_PRO_API_KEY", "").strip()


def detect_manual_dir() -> Path:
    candidates = [
        os.getenv("MANUAL_TOKENS_DIR", ""),
        str(BASE_DIR / "manual_tokens"),
        str(BASE_DIR / "manul_tokens"),
        str(BASE_DIR.parent / "manual_tokens"),
        str(Path.cwd() / "manual_tokens"),
        "C:/token_manual_data/manual_tokens",
        "C:/token_manual_data/manul_tokens",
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
TOP_CACHE_FILE = APP_DATA_DIR / "coingecko_top1000_cache.json"


# ============================================================
# FASTAPI
# ============================================================

app = FastAPI(title="Token Unlock Tracker Backend", version=APP_VERSION)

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


def fallback_chart_from_detail(d: Dict[str, Any], range_name: str) -> Dict[str, Any]:
    token = d.get("token", {})
    mkt = d.get("live_market_data", {})
    spark = mkt.get("sparkline_7d") or []
    now_ms = int(time.time() * 1000)
    prices = []
    if isinstance(spark, list) and spark:
        if range_name == "1d":
            vals = spark[-24:] if len(spark) >= 24 else spark
            step_ms = 60 * 60 * 1000
        else:
            vals = spark
            step_ms = 60 * 60 * 1000
        start = now_ms - step_ms * (len(vals) - 1)
        prices = [[start + i * step_ms, n(v)] for i, v in enumerate(vals) if n(v) > 0]
    return {
        "token": token,
        "range": range_name,
        "source": "fallback_sparkline_7d" if prices else "empty",
        "prices": prices,
        "market_caps": [],
        "total_volumes": [],
        "message": "Fallback chart from CoinGecko 7D sparkline." if prices else "Chart data not available for this token.",
    }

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
    if not MANUAL_DIR.exists():
        return []
    bad_ext = {".py", ".dart", ".txt", ".md", ".csv", ".zip", ".png", ".jpg", ".jpeg", ".webp"}
    files = []
    for p in MANUAL_DIR.iterdir():
        if p.is_file() and p.suffix.lower() not in bad_ext:
            files.append(p)
    return sorted(files, key=lambda x: x.name.lower())


def load_all_files() -> None:
    MANUAL.clear()
    MANUAL_ALIAS.clear()
    MASTER.clear()
    MASTER_ALIAS.clear()
    MECH.clear()
    MECH_ALIAS.clear()
    LOADED_FILES.clear()
    LOAD_ERRORS.clear()
    DETAIL_CACHE.clear()
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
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


def fetch_market_page(page: int, sparkline: bool = True) -> List[Dict[str, Any]]:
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


def save_top_cache(rows: List[Dict[str, Any]]) -> None:
    if not rows:
        return
    try:
        write_json(
            TOP_CACHE_FILE,
            {
                "version": APP_VERSION,
                "saved_at": datetime.utcnow().isoformat(),
                "ts": time.time(),
                "rows": rows,
            },
        )
    except Exception as exc:
        print(f"Could not save top cache: {exc}")


def rebuild_market_index() -> None:
    """Build O(1) lookup index for CoinGecko top-market rows."""
    idx: Dict[str, Dict[str, Any]] = {}
    for row in TOP_MARKETS_CACHE.get("rows") or []:
        if not isinstance(row, dict):
            continue
        for x in [
            row.get("id"),
            row.get("coingecko_id"),
            row.get("symbol"),
            row.get("name"),
            row.get("rank"),
        ]:
            k = key(x)
            if k:
                idx[k] = row
            l = low(x)
            if l:
                idx[l] = row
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
    rows = TOP_MARKETS_CACHE.get("rows") or []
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
    try:
        payload = read_json(TOP_CACHE_FILE, {})
        rows = payload.get("rows") if isinstance(payload, dict) else []
        if isinstance(rows, list) and rows:
            TOP_MARKETS_CACHE.update({"ts": n(payload.get("ts"), time.time()), "rows": rows})
            rebuild_market_index()
            print(f"Loaded CoinGecko disk cache: {len(rows)} tokens")
    except Exception as exc:
        print(f"Could not load top cache: {exc}")


def fetch_top_markets(limit: int = APP_TOKEN_LIMIT, sparkline: bool = True, force: bool = False) -> List[Dict[str, Any]]:
    """Fetch CoinGecko top markets.

    This version keeps the app fast by:
    - using disk/in-memory cache when it is complete enough,
    - fetching pages concurrently when refresh is needed,
    - rebuilding O(1) lookup indexes after every cache update.
    """
    limit = max(1, min(int(limit), APP_TOKEN_LIMIT))
    now = time.time()
    cached_rows = TOP_MARKETS_CACHE.get("rows") or []

    if not TOP_MARKETS_INDEX and cached_rows:
        rebuild_market_index()

    if not force and cached_rows and len(cached_rows) >= limit and now - TOP_MARKETS_CACHE.get("ts", 0.0) < TOP_TTL:
        return cached_rows[:limit]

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
        seen = set()
        clean_rows = []
        for row in rows:
            rid = key(row.get("id"))
            if rid and rid not in seen:
                clean_rows.append(row)
                seen.add(rid)

        TOP_MARKETS_CACHE.update({"ts": now, "rows": clean_rows[:limit]})
        rebuild_market_index()
        _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
        APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
        save_top_cache(clean_rows[:limit])
        return TOP_MARKETS_CACHE["rows"][:limit]

    if cached_rows:
        rebuild_market_index()
    return cached_rows[:limit]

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
    current_rows = TOP_MARKETS_CACHE.get("rows") or []
    cache_age = now - float(TOP_MARKETS_CACHE.get("ts") or 0.0)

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
        rows = fetch_top_markets(APP_TOKEN_LIMIT, sparkline=True, force=force)
        if rows:
            rebuild_market_index()
            prebuild_light_rows(APP_TOKEN_LIMIT)
            # Only clear live-value caches AFTER a successful refresh.
            MARKET_CACHE.clear()
            DETAIL_CACHE.clear()
            DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
            UNLOCK_WINDOWS_CACHE.update({"ts": 0.0, "date": "", "data": None})
            EVENTS_CACHE.clear()
            SEARCH_CACHE.clear()
            _PRICE_MAP_CACHE.update({"ts": 0.0, "data": {}})
            APP_ROWS_CACHE.update({"ts": 0.0, "limit": 0, "data": None})
            prebuild_light_rows(APP_TOKEN_LIMIT)

        REFRESH_STATE["last_refresh"] = datetime.utcnow().isoformat()
        REFRESH_STATE["top_market_count"] = len(TOP_MARKETS_CACHE.get("rows") or [])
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

    if not TOP_MARKETS_INDEX and TOP_MARKETS_CACHE.get("rows"):
        rebuild_market_index()

    row = TOP_MARKETS_INDEX.get(ident_key) or TOP_MARKETS_INDEX.get(ident_low)
    if row:
        return row

    if allow_network:
        fetch_top_markets(APP_TOKEN_LIMIT, sparkline=True, force=False)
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
    MARKET_CACHE[cg_id] = {"ts": now, "data": fresh}

    # Replace this coin inside the top cache so list/search/detail all see it.
    rows = TOP_MARKETS_CACHE.get("rows") or []
    replaced = False
    for i, row in enumerate(rows):
        if key(row.get("id") or row.get("coingecko_id")) == cg_id:
            rows[i] = fresh
            replaced = True
            break
    if not replaced and rows:
        rows.append(fresh)

    if rows:
        TOP_MARKETS_CACHE.update({"ts": now, "rows": rows[:APP_TOKEN_LIMIT]})
        rebuild_market_index()
        try:
            LIGHT_ROW_INDEX[cg_id] = light_row_from_market(fresh)
        except Exception:
            pass

    # Clear live-value caches because future unlock USD depends on price.
    DETAIL_CACHE.pop(cg_id, None)
    DASHBOARD_CACHE.update({"ts": 0.0, "data": None})
    EVENTS_CACHE.clear()
    SEARCH_CACHE.clear()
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
    if cg_id in MARKET_CACHE and now - MARKET_CACHE[cg_id]["ts"] < PRICE_TTL:
        return MARKET_CACHE[cg_id]["data"]

    if not allow_network:
        out = fallback_market(raw, cg_id)
        if cg_id:
            MARKET_CACHE[cg_id] = {"ts": now, "data": out}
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
        MARKET_CACHE[cg_id] = {"ts": now, "data": out}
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
    if cache_key in DETAIL_CACHE and now - DETAIL_CACHE[cache_key]["ts"] < PRICE_TTL:
        return DETAIL_CACHE[cache_key]["data"]
    if market_row is None:
        market_row = top_market_by_identifier(identifier)
    lookup_ids = [identifier]
    if market_row:
        lookup_ids += [market_row.get("id"), market_row.get("symbol"), market_row.get("name")]
    rec = None
    source = "coingecko_only"
    for x in lookup_ids:
        rec, source = find_manual_master(x)
        if rec:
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
    DETAIL_CACHE[cache_key] = {"ts": now, "data": copy.deepcopy(result)}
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
    rec = None
    source = "coingecko_only"
    for x in [mkt.get("id"), mkt.get("symbol"), mkt.get("name")]:
        rec, source = find_manual_master(x)
        if rec:
            break
    if rec:
        try:
            preview = preview_from_raw(rec.get("data", {}), mkt, source)
        except Exception:
            preview = coingecko_preview(mkt)
            preview["data_source_internal"] = source
            preview["has_unlock_data"] = True
    else:
        preview = coingecko_preview(mkt)
    symbol = mkt.get("symbol")
    max_supply_display = tok(mkt.get("max_supply_raw"), symbol) if n(mkt.get("max_supply_raw")) else "Not available"
    return {
        "identifier": mkt.get("id"),
        "id": mkt.get("id"),
        "slug": mkt.get("id"),
        "symbol": mkt.get("symbol"),
        "name": mkt.get("name"),
        "logo": mkt.get("image") or mkt.get("logo"),
        "image": mkt.get("image") or mkt.get("logo"),
        "coingecko_id": mkt.get("id"),
        "rank": mkt.get("rank"),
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
        "circulating_supply": tok(mkt.get("circulating_supply_raw"), symbol),
        "circulating_supply_raw": mkt.get("circulating_supply_raw"),
        "total_supply": tok(mkt.get("total_supply_raw"), symbol) if n(mkt.get("total_supply_raw")) else "Not available",
        "total_supply_raw": mkt.get("total_supply_raw"),
        "max_supply": max_supply_display,
        "max_supply_raw": mkt.get("max_supply_raw"),
        "max_supply_available": mkt.get("max_supply_available"),
        **preview,
    }


def build_app_rows(limit: int = APP_TOKEN_LIMIT) -> Dict[str, Any]:
    rows = [light_row_from_market(m) for m in fetch_top_markets(limit, sparkline=True)]
    return {
        "ok": True,
        "source": "coingecko_top_1000_with_manual_master_mechanism_overlay",
        "target_limit": limit,
        "total": len(rows),
        "count": len(rows),
        "tokens_with_unlock_data": sum(1 for r in rows if r.get("has_unlock_data")),
        "tokens_with_unclassified_supply": sum(1 for r in rows if r.get("has_unclassified")),
        "price_cache_ttl_seconds": PRICE_TTL,
        "note": "CoinGecko top 1000 is the live market base. Manual tokenomics, MASTER_BACKUP, and supply mechanism are overlaid when matched. CoinGecko-only tokens use circulating supply as unlocked and max/total minus circulating as locked.",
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
    rows = TOP_MARKETS_CACHE.get("rows") or []

    if rows and len(rows) >= limit:
        return rows[:limit]

    if allow_network:
        fetched = fetch_top_markets(limit, sparkline=sparkline, force=(len(rows) < limit))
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
    for cg_id, payload in MARKET_CACHE.items():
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

    if use_cache and cache_key in EVENTS_CACHE and now - EVENTS_CACHE[cache_key]["ts"] < DASHBOARD_TTL:
        return EVENTS_CACHE[cache_key]["data"]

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
        EVENTS_CACHE[cache_key] = {"ts": now, "data": rows}

    return rows


def build_app_rows(limit: int = APP_TOKEN_LIMIT, allow_network: bool = False) -> Dict[str, Any]:
    """
    Fast token list for the app.
    Reads prebuilt LIGHT_ROW_INDEX when available, so /tokens can return paginated rows fast.
    """
    limit = max(1, min(int(limit), APP_TOKEN_LIMIT))
    now = time.time()

    if APP_ROWS_CACHE.get("data") and APP_ROWS_CACHE.get("limit", 0) >= limit and now - APP_ROWS_CACHE.get("ts", 0.0) < SEARCH_TTL:
        cached = APP_ROWS_CACHE["data"]
        rows = (cached.get("tokens") or [])[:limit]
        loaded_count = len(cached.get("tokens") or [])
        target_count = int(cached.get("tokens_target_count") or cached.get("target_limit") or limit)
        full_ready = bool(cached.get("is_full_cache_ready")) or loaded_count >= target_count
        return {
            **cached,
            "tokens": rows,
            "items": rows,
            "count": len(rows),
            "page_count": len(rows),
            "total": loaded_count,
            "loaded_total": loaded_count,
            "tokens_loaded_count": loaded_count,
            "target_total": target_count,
            "tokens_target_count": target_count,
            "is_full_cache_ready": full_ready,
            "is_loading_full_1000": not full_ready,
            "cache_hit": True,
        }

    if TOP_MARKETS_CACHE.get("rows") and not TOP_MARKETS_INDEX:
        rebuild_market_index()

    if TOP_MARKETS_CACHE.get("rows") and not LIGHT_ROW_INDEX:
        prebuild_light_rows(limit)

    rows: List[Dict[str, Any]] = []
    seen = set()

    if LIGHT_ROW_INDEX:
        for row in LIGHT_ROW_INDEX.values():
            rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
            if rid and rid not in seen:
                seen.add(rid)
                rows.append(row)
            if len(rows) >= limit:
                break
    else:
        markets = cached_top_market_rows(limit, allow_network=allow_network, sparkline=True)
        for m in markets:
            try:
                row = light_row_from_market(m)
            except Exception:
                continue
            rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
            if rid and rid not in seen:
                seen.add(rid)
                rows.append(row)

    # If CoinGecko cache is empty or thin, do not return a blank screen.
    # Use manual/master files immediately and let top-1000 refresh in background.
    if len(rows) < min(limit, 50):
        for table in [MANUAL, MASTER]:
            for rec in table.values():
                if len(rows) >= limit:
                    break
                raw = rec.get("data", {})
                m = rec.get("meta", token_meta(raw))
                cg_id = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name"))
                rid = key(cg_id or m.get("symbol") or m.get("name"))
                if not rid or rid in seen:
                    continue
                mkt = fallback_market(raw, cg_id)
                mkt["id"] = mkt.get("id") or cg_id
                mkt["coingecko_id"] = mkt.get("coingecko_id") or cg_id
                mkt["symbol"] = mkt.get("symbol") or s(m.get("symbol")).upper()
                mkt["name"] = mkt.get("name") or m.get("name")
                mkt["logo"] = mkt.get("logo") or m.get("logo") or ""
                mkt["image"] = mkt.get("image") or mkt.get("logo") or ""
                try:
                    row = light_row_from_market(mkt)
                except Exception:
                    row = {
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
                    }
                seen.add(rid)
                rows.append(row)
            if len(rows) >= limit:
                break

    loaded_count = len(rows)
    target_count = limit
    full_ready = loaded_count >= target_count and len(TOP_MARKETS_CACHE.get("rows") or []) >= target_count

    data = {
        "ok": True,
        "source": "cache_first_coingecko_top1000_with_manual_master_overlay",
        "target_limit": limit,
        "target_total": target_count,
        "tokens_target_count": target_count,
        "loaded_total": loaded_count,
        "tokens_loaded_count": loaded_count,
        "total": loaded_count,
        "count": loaded_count,
        "is_full_cache_ready": full_ready,
        "is_loading_full_1000": not full_ready,
        "cache_status": "ready" if full_ready else "warming",
        "cache_hit": False,
        "network_allowed": allow_network,
        "top_market_cache_count": len(TOP_MARKETS_CACHE.get("rows") or []),
        "top_market_index_count": len(TOP_MARKETS_INDEX),
        "light_row_index_count": len(LIGHT_ROW_INDEX),
        "tokens_with_unlock_data": sum(1 for r in rows if r.get("has_unlock_data")),
        "tokens_with_unclassified_supply": sum(1 for r in rows if r.get("has_unclassified")),
        "price_cache_ttl_seconds": PRICE_TTL,
        "search_cache_ttl_seconds": SEARCH_TTL,
        "refresh_state": REFRESH_STATE,
        "note": "Fast list uses prebuilt rows and pagination. Show loading until is_full_cache_ready=true / tokens_loaded_count reaches tokens_target_count.",
        "tokens": rows,
        "items": rows,
    }

    APP_ROWS_CACHE.update({"ts": now, "limit": limit, "data": data})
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
    """
    Search is cache-first:
    - no CoinGecko network call,
    - uses prebuilt LIGHT_ROW_INDEX when available,
    - manual/master files are searched so results do not show blank while top1000 refreshes.
    """
    limit = max(1, min(int(limit), 200))
    ql = low(q)
    cache_key = f"q={ql}:limit={limit}:top={len(TOP_MARKETS_CACHE.get('rows') or [])}:light={len(LIGHT_ROW_INDEX)}:manual={len(MANUAL)}:master={len(MASTER)}"
    now = time.time()

    if use_cache and cache_key in SEARCH_CACHE and now - SEARCH_CACHE[cache_key]["ts"] < SEARCH_TTL:
        return SEARCH_CACHE[cache_key]["data"]

    if TOP_MARKETS_CACHE.get("rows") and not LIGHT_ROW_INDEX:
        prebuild_light_rows(APP_TOKEN_LIMIT)

    rows: List[Dict[str, Any]] = []
    seen = set()

    # 1) Search prebuilt CoinGecko top rows without blocking.
    if LIGHT_ROW_INDEX:
        for row in LIGHT_ROW_INDEX.values():
            text_blob = " ".join([s(row.get("name")), s(row.get("symbol")), s(row.get("id")), s(row.get("coingecko_id")), s(row.get("slug"))]).lower()
            if ql and ql not in text_blob:
                continue
            rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
            if rid and rid not in seen:
                seen.add(rid)
                rows.append(row)
            if len(rows) >= limit:
                SEARCH_CACHE[cache_key] = {"ts": now, "data": rows}
                return rows
    else:
        for mkt in cached_top_market_rows(APP_TOKEN_LIMIT, allow_network=False, sparkline=True):
            text_blob = " ".join([s(mkt.get("name")), s(mkt.get("symbol")), s(mkt.get("id")), s(mkt.get("coingecko_id")), s(mkt.get("slug"))]).lower()
            if ql and ql not in text_blob:
                continue
            try:
                row = light_row_from_market(mkt)
            except Exception:
                continue
            rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
            if rid and rid not in seen:
                seen.add(rid)
                rows.append(row)
            if len(rows) >= limit:
                SEARCH_CACHE[cache_key] = {"ts": now, "data": rows}
                return rows

    # 2) Search manual corrected files and master rows.
    for table in [MANUAL, MASTER]:
        for rec in table.values():
            row = manual_search_row(rec, q)
            if not row:
                continue
            rid = key(row.get("coingecko_id") or row.get("id") or row.get("symbol") or row.get("name"))
            if rid and rid in seen:
                continue
            if rid:
                seen.add(rid)
            rows.append(row)
            if len(rows) >= limit:
                SEARCH_CACHE[cache_key] = {"ts": now, "data": rows}
                return rows

    SEARCH_CACHE[cache_key] = {"ts": now, "data": rows}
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

    cache_ready = len(TOP_MARKETS_CACHE.get("rows") or []) >= APP_TOKEN_LIMIT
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
            "top_market_cache_count": len(TOP_MARKETS_CACHE.get("rows") or []),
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
    now = time.time()
    if DASHBOARD_CACHE["data"] and now - DASHBOARD_CACHE["ts"] < DASHBOARD_TTL:
        return DASHBOARD_CACHE["data"]

    token_rows_data = build_app_rows(APP_TOKEN_LIMIT, allow_network=False)
    token_rows = token_rows_data.get("tokens", [])
    tokens_loaded_count = int(token_rows_data.get("tokens_loaded_count") or len(token_rows))
    tokens_target_count = int(token_rows_data.get("tokens_target_count") or APP_TOKEN_LIMIT)
    is_full_cache_ready = bool(token_rows_data.get("is_full_cache_ready"))
    windows = unlock_windows_data()
    today_events = windows["today"]["events"]
    seven_events = windows["seven_days"]["events"]
    thirty_events = windows["thirty_days"]["events"]

    total_mc = sum(n(r.get("market_cap_raw")) for r in token_rows)

    data = {
        "version": APP_VERSION,
        "fast_mode": True,
        "tokens_count": len(token_rows),
        "tokens_loaded_count": tokens_loaded_count,
        "tokens_target_count": tokens_target_count,
        "target_total": tokens_target_count,
        "is_full_cache_ready": is_full_cache_ready,
        "is_loading_full_1000": not is_full_cache_ready,
        "cache_status": "ready" if is_full_cache_ready else "warming",
        "tokens_with_unlock_data": sum(1 for r in token_rows if r.get("has_unlock_data")),
        "tokens_with_unclassified_supply": sum(1 for r in token_rows if r.get("has_unclassified")),
        "total_market_cap": total_mc,
        "total_market_cap_fmt": usd(total_mc),
        "today_unlock_count": len(today_events),
        "today_unlock_value": total_event_value(today_events),
        "today_unlock_value_fmt": usd(total_event_value(today_events)),
        "seven_day_unlock_count": len(seven_events),
        "seven_day_unlock_value": total_event_value(seven_events),
        "seven_day_unlock_value_fmt": usd(total_event_value(seven_events)),
        "thirty_day_unlock_count": len(thirty_events),
        "thirty_day_unlock_value": total_event_value(thirty_events),
        "thirty_day_unlock_value_fmt": usd(total_event_value(thirty_events)),
        "total_future_unlock_count": len(thirty_events),
        "total_future_unlock_value": total_event_value(thirty_events),
        "total_future_unlock_value_fmt": usd(total_event_value(thirty_events)),
        "top_today_unlocks": today_events[:20],
        "top_7d_unlocks": seven_events[:20],
        "top_30d_unlocks": thirty_events[:20],
        "unlock_windows": {
            "today": {k: v for k, v in windows["today"].items() if k not in {"events", "items"}},
            "seven_days": {k: v for k, v in windows["seven_days"].items() if k not in {"events", "items"}},
            "thirty_days": {k: v for k, v in windows["thirty_days"].items() if k not in {"events", "items"}},
        },
        "price_cache_ttl_seconds": PRICE_TTL,
        "auto_price_refresh": AUTO_PRICE_REFRESH,
        "refresh_state": REFRESH_STATE,
        "calendar_cache_ttl_seconds": PRICE_TTL,
        "search_cache_ttl_seconds": SEARCH_TTL,
        "cache_note": "Fast dashboard uses cached token rows and today/7D/30D unlock windows. It does not scan all future history on first load.",
    }

    DASHBOARD_CACHE.update({"ts": now, "data": data})
    return data


# ============================================================
# STARTUP
# ============================================================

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
        "manual_token_count": len(MANUAL),
        "master_token_count": len(MASTER),
        "mechanism_token_count": len(MECH),
        "top_market_count": len(TOP_MARKETS_CACHE["rows"]),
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
        "manual_token_count": len(MANUAL),
        "master_token_count": len(MASTER),
        "mechanism_token_count": len(MECH),
        "top_market_count": len(TOP_MARKETS_CACHE["rows"]),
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
    MARKET_CACHE.clear()
    CHART_CACHE.clear()
    DETAIL_CACHE.clear()
    EVENTS_CACHE.clear()
    SEARCH_CACHE.clear()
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
    rows = TOP_MARKETS_CACHE.get("rows") or []
    cache_age = now - float(TOP_MARKETS_CACHE.get("ts") or 0.0)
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


@app.get("/tokens")
def tokens(
    background_tasks: BackgroundTasks,
    limit: int = Query(APP_TOKEN_LIMIT, ge=1, le=APP_TOKEN_LIMIT),
    page: int = Query(1, ge=1),
    page_size: int = Query(PAGE_DEFAULT_SIZE, ge=10, le=250),
    source: str = Query("app1000"),
    fast: bool = Query(True),
    refresh: bool = Query(False),
):
    """Paginated token list for fast app opening and Load More / page button UI."""
    if source not in {"app1000", "coingecko", "top1000"}:
        raise HTTPException(status_code=400, detail="Use source=app1000")

    cached_rows = TOP_MARKETS_CACHE.get("rows") or []
    if refresh or len(cached_rows) < limit:
        background_tasks.add_task(refresh_top_markets_background)

    # fast=True means cache/manual first and no network wait.
    # fast=False allows a direct CoinGecko fetch if cache is empty/stale/incomplete.
    all_rows_data = build_app_rows(limit, allow_network=not fast)
    all_rows = all_rows_data.get("tokens") or []

    start = (page - 1) * page_size
    end = start + page_size
    page_rows = all_rows[start:end]
    total = len(all_rows)
    total_pages = max(1, math.ceil(total / page_size)) if total else 0
    has_next = end < total
    has_previous = page > 1 and total > 0
    target_total = all_rows_data.get("tokens_target_count") or all_rows_data.get("target_total") or limit
    loaded_total = all_rows_data.get("tokens_loaded_count") or total
    is_full_cache_ready = bool(all_rows_data.get("is_full_cache_ready"))

    return {
        **all_rows_data,
        "tokens": page_rows,
        "items": page_rows,
        "count": len(page_rows),
        "page_count": len(page_rows),
        "total": total,
        "total_count": total,
        "target_total": target_total,
        "tokens_target_count": target_total,
        "loaded_total": loaded_total,
        "tokens_loaded_count": loaded_total,
        "is_full_cache_ready": is_full_cache_ready,
        "is_loading_full_1000": not is_full_cache_ready,
        "cache_status": "ready" if is_full_cache_ready else "warming",
        "page": page,
        "page_size": page_size,
        "total_pages": total_pages,
        "has_next": has_next,
        "has_previous": has_previous,
        "next_page": page + 1 if has_next else None,
        "previous_page": page - 1 if has_previous else None,
        "page_button": {
            "enabled": has_next,
            "label": "Load More",
            "next_page": page + 1 if has_next else None,
            "endpoint": f"/tokens?page={page + 1}&page_size={page_size}&limit={limit}&source={source}&fast={str(fast).lower()}",
        },
        "pagination_note": "Use page_button.endpoint for the next page button or infinite scroll.",
    }


@app.get("/dashboard")
def dashboard():
    return dashboard_data()


@app.get("/dashboard-lite")
def dashboard_lite():
    """Fast dashboard endpoint for the Flutter first screen.

    It scans 30D events once, then slices today and 7D from the same cached result.
    """
    token_rows_data = build_app_rows(APP_TOKEN_LIMIT, allow_network=False)
    token_rows = token_rows_data.get("tokens", [])
    tokens_loaded_count = int(token_rows_data.get("tokens_loaded_count") or len(token_rows))
    tokens_target_count = int(token_rows_data.get("tokens_target_count") or APP_TOKEN_LIMIT)
    is_full_cache_ready = bool(token_rows_data.get("is_full_cache_ready"))
    windows = unlock_windows_data()
    today_events = windows["today"]["events"]
    seven_events = windows["seven_days"]["events"]
    thirty_events = windows["thirty_days"]["events"]

    def total_value(evs: List[Dict[str, Any]]) -> float:
        return sum(n(e.get("total_usd")) for e in evs)

    return {
        "version": APP_VERSION,
        "lite": True,
        "tokens_count": len(token_rows),
        "tokens_loaded_count": tokens_loaded_count,
        "tokens_target_count": tokens_target_count,
        "target_total": tokens_target_count,
        "is_full_cache_ready": is_full_cache_ready,
        "is_loading_full_1000": not is_full_cache_ready,
        "cache_status": "ready" if is_full_cache_ready else "warming",
        "tokens_with_unlock_data": sum(1 for r in token_rows if r.get("has_unlock_data")),
        "tokens_with_unclassified_supply": sum(1 for r in token_rows if r.get("has_unclassified")),
        "total_market_cap": sum(n(r.get("market_cap_raw")) for r in token_rows),
        "total_market_cap_fmt": usd(sum(n(r.get("market_cap_raw")) for r in token_rows)),
        "today_unlock_count": windows["today"]["coin_count"],
        "today_unlock_event_count": len(today_events),
        "today_unlock_value": total_value(today_events),
        "today_unlock_value_fmt": usd(total_value(today_events)),
        "seven_day_unlock_count": windows["seven_days"]["coin_count"],
        "seven_day_unlock_event_count": len(seven_events),
        "seven_day_unlock_value": total_value(seven_events),
        "seven_day_unlock_value_fmt": usd(total_value(seven_events)),
        "thirty_day_unlock_count": windows["thirty_days"]["coin_count"],
        "thirty_day_unlock_event_count": len(thirty_events),
        "thirty_day_unlock_value": total_value(thirty_events),
        "thirty_day_unlock_value_fmt": usd(total_value(thirty_events)),
        "total_future_unlock_count": len(thirty_events),
        "total_future_unlock_value": total_value(thirty_events),
        "total_future_unlock_value_fmt": usd(total_value(thirty_events)),
        "top_today_unlocks": today_events[:20],
        "top_7d_unlocks": seven_events[:20],
        "top_30d_unlocks": thirty_events[:20],
        "price_cache_ttl_seconds": PRICE_TTL,
        "auto_price_refresh": AUTO_PRICE_REFRESH,
        "refresh_state": REFRESH_STATE,
        "today_data_ready": windows["today"].get("data_ready", True),
        "seven_day_data_ready": windows["seven_days"].get("data_ready", True),
        "thirty_day_data_ready": windows["thirty_days"].get("data_ready", True),
        "still_loading_prices": any([windows["today"].get("still_loading_prices"), windows["seven_days"].get("still_loading_prices"), windows["thirty_days"].get("still_loading_prices")]),
        "note": "Fast dashboard-lite endpoint. It reuses one 30D event scan, falls back to exact today/7D scans if needed, and exposes loading flags for shimmer instead of fake zero.",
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
        "sparkline_7d": mkt.get("sparkline_7d") or [],
        "price_cache_ttl_seconds": PRICE_TTL,
        "refreshed": bool(refresh or force),
        "last_updated_at": mkt.get("last_updated_at"),
        "stage": "header",
    }


@app.get("/tokens/{identifier}")
def token_detail(identifier: str):
    mr = top_market_by_identifier(identifier)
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


@app.get("/tokens/{identifier}/chart")
def chart(
    identifier: str,
    range: str = Query("7d", pattern="^(1d|7d|30d|90d|1y|all)$"),
):
    """Stage 2 detail page endpoint: chart lookup without building full token detail first."""
    mkt = top_market_by_identifier(identifier)
    cg_id = key((mkt or {}).get("id") or (mkt or {}).get("coingecko_id") or identifier)

    if not mkt:
        rec, _source = find_manual_master(identifier)
        if rec:
            raw = rec.get("data", {})
            m = rec.get("meta", token_meta(raw))
            cg_id = key(m.get("coingecko_id") or m.get("slug") or m.get("symbol") or m.get("name") or identifier)

    days = {"1d": "1", "7d": "7", "30d": "30", "90d": "90", "1y": "365", "all": "max"}.get(range, "7")
    ck = f"{cg_id}:{days}"
    now = time.time()

    if ck in CHART_CACHE and now - CHART_CACHE[ck]["ts"] < CHART_TTL:
        return CHART_CACHE[ck]["data"]

    # Ultra-fast chart path: use cached 7D sparkline for 1D/7D so detail page
    # does not wait on a separate CoinGecko market_chart request.
    spark = (mkt or {}).get("sparkline_7d") or []
    if range in {"1d", "7d"} and isinstance(spark, list) and spark:
        vals = spark[-24:] if range == "1d" and len(spark) >= 24 else spark
        step_ms = 60 * 60 * 1000
        now_ms = int(time.time() * 1000)
        start_ms = now_ms - step_ms * (len(vals) - 1)
        prices = [[start_ms + i * step_ms, n(v)] for i, v in enumerate(vals) if n(v) > 0]
        out = {
            "token": {
                "id": cg_id,
                "slug": cg_id,
                "symbol": (mkt or {}).get("symbol"),
                "name": (mkt or {}).get("name"),
                "coingecko_id": cg_id,
                "logo": (mkt or {}).get("image") or (mkt or {}).get("logo"),
                "image": (mkt or {}).get("image") or (mkt or {}).get("logo"),
                "rank": (mkt or {}).get("rank"),
            },
            "range": range,
            "source": "cached_sparkline_7d_fast",
            "prices": prices,
            "market_caps": [],
            "total_volumes": [],
            "stage": "chart",
            "message": "Fast chart from cached CoinGecko sparkline. Use 30D/90D/1Y for network market_chart if needed.",
        }
        CHART_CACHE[ck] = {"ts": now, "data": out}
        return out

    interval = "hourly" if days in ["1", "7", "30", "90"] else "daily"
    data = cg_get(
        f"/coins/{cg_id}/market_chart",
        {
            "vs_currency": "usd",
            "days": days,
            "interval": interval,
        },
        timeout=COINGECKO_TIMEOUT + 8,
    )

    if isinstance(data, dict) and isinstance(data.get("prices"), list) and data.get("prices"):
        token_obj = {
            "id": cg_id,
            "slug": cg_id,
            "symbol": (mkt or {}).get("symbol"),
            "name": (mkt or {}).get("name"),
            "coingecko_id": cg_id,
            "logo": (mkt or {}).get("image") or (mkt or {}).get("logo"),
            "image": (mkt or {}).get("image") or (mkt or {}).get("logo"),
            "rank": (mkt or {}).get("rank"),
        }
        out = {
            "token": token_obj,
            "range": range,
            "source": "coingecko",
            "prices": data.get("prices") or [],
            "market_caps": data.get("market_caps") or [],
            "total_volumes": data.get("total_volumes") or [],
            "stage": "chart",
        }
    else:
        d = build_detail(identifier, market_row=mkt)
        out = fallback_chart_from_detail(d, range)
        out["stage"] = "chart"

    CHART_CACHE[ck] = {"ts": now, "data": out}
    return out


@app.get("/today")
def today():
    evs = collect_events(0, limit=50000)
    total = sum(n(e.get("total_usd")) for e in evs)
    return {
        "date": today_date().isoformat(),
        "count": len(evs),
        "total_value_usd": total,
        "total_value_usd_fmt": usd(total),
        "events": sorted(evs, key=lambda e: n(e.get("total_usd")), reverse=True),
        "items": sorted(evs, key=lambda e: n(e.get("total_usd")), reverse=True),
    }


@app.get("/unlocks-summary")
def unlocks_summary():
    windows = unlock_windows_data()
    return {
        "date": today_date().isoformat(),
        "today": windows["today"],
        "seven_days": windows["seven_days"],
        "thirty_days": windows["thirty_days"],
        "summary_cards": [
            {"title": "Today Unlocks", "days": 0, "count": windows["today"].get("coin_count", windows["today"]["count"]), "event_count": windows["today"]["count"], "display": str(windows["today"].get("coin_count", windows["today"]["count"])), "total_value_usd": windows["today"]["total_value_usd"]},
            {"title": "7D Unlocks", "days": 7, "count": windows["seven_days"].get("coin_count", windows["seven_days"]["count"]), "event_count": windows["seven_days"]["count"], "display": str(windows["seven_days"].get("coin_count", windows["seven_days"]["count"])), "total_value_usd": windows["seven_days"]["total_value_usd"]},
            {"title": "30D Unlocks", "days": 30, "count": windows["thirty_days"].get("coin_count", windows["thirty_days"]["count"]), "event_count": windows["thirty_days"]["count"], "display": str(windows["thirty_days"].get("coin_count", windows["thirty_days"]["count"])), "total_value_usd": windows["thirty_days"]["total_value_usd"]},
        ],
        "price_cache_ttl_seconds": PRICE_TTL,
        "search_cache_ttl_seconds": SEARCH_TTL,
    }


@app.get("/calendar")
def calendar(
    days: int = Query(30, ge=1, le=3650),
    limit_per_day: int = Query(50, ge=1, le=500),
    limit: int = Query(5000, ge=1, le=50000),
):
    evs = collect_events(days, limit=limit)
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
    windows = unlock_windows_data()

    return {
        "days": days,
        "count": len(evs),
        "calendar": calendar_rows,
        "items": calendar_rows,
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
        "price_cache_ttl_seconds": PRICE_TTL,
        "search_cache_ttl_seconds": SEARCH_TTL,
        "note": "Calendar is optimized and cache-first. It now also returns Today, 7D, and 30D unlock sections for app cards.",
    }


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


@app.get("/with-unlocks")
def with_unlocks(limit: int = Query(200, ge=1, le=1000)):
    rows = [r for r in build_app_rows(APP_TOKEN_LIMIT).get("tokens", []) if r.get("has_unlock_data")]
    return {
        "count": len(rows[:limit]),
        "tokens": rows[:limit],
        "items": rows[:limit],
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


if __name__ == "__main__":
    # Run directly with: python app_v67_fast_pages_backend.py
    # For reload during development, use: uvicorn app_v67_fast_pages_backend:app --reload --host 127.0.0.1 --port 8000
    uvicorn.run(app, host="127.0.0.1", port=int(os.getenv("PORT", "8000")))