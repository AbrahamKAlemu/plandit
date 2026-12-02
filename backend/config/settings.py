"""
Django settings for the Plandit API.

Every secret and environment-specific value comes from environment variables
(or a local .env file, see .env.example). Nothing secret lives in this file.
"""

import os
from pathlib import Path
from urllib.parse import quote

import dj_database_url
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


def env(name: str, default: str = "") -> str:
    return os.environ.get(name, default)


def env_bool(name: str, default: bool = False) -> bool:
    value = os.environ.get(name)
    if value is None:
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


def env_list(name: str, default: str = "") -> list[str]:
    return [item.strip() for item in env(name, default).split(",") if item.strip()]


# --- Core -------------------------------------------------------------------

DEBUG = env_bool("DJANGO_DEBUG", False)

SECRET_KEY = env("DJANGO_SECRET_KEY")
if not SECRET_KEY:
    if not DEBUG:
        raise RuntimeError("DJANGO_SECRET_KEY must be set when DJANGO_DEBUG is off.")
    SECRET_KEY = "insecure-dev-only-key"

ALLOWED_HOSTS = env_list("DJANGO_ALLOWED_HOSTS", "localhost,127.0.0.1")
CSRF_TRUSTED_ORIGINS = env_list("DJANGO_CSRF_TRUSTED_ORIGINS")

INSTALLED_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "rest_framework",
    "corsheaders",
    "plandit.core",
    "plandit.places",
    "plandit.saved",
    "plandit.plans",
    "plandit.waitlist",
    "plandit.shares",
    "plandit.friends",
    "plandit.groups",
    "resolution",
]

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    # Only views decorated with a policy get a header (public_forms.public_page_csp); SECURE_CSP is unset.
    "django.middleware.csp.ContentSecurityPolicyMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "corsheaders.middleware.CorsMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

# --- Database: Supabase Postgres when deployed, local Postgres in development ---

database_url = env("DATABASE_URL")
if not database_url and DEBUG:
    local_database_password = env("POSTGRES_PASSWORD")
    if not local_database_password:
        raise RuntimeError("POSTGRES_PASSWORD must be set for local development.")
    database_url = f"postgresql://plandit:{quote(local_database_password, safe='')}@127.0.0.1:5433/plandit"
if not database_url:
    raise RuntimeError("DATABASE_URL must be set when DJANGO_DEBUG is off.")

DATABASES = {
    "default": dj_database_url.config(
        default=database_url,
        conn_max_age=int(env("DATABASE_CONN_MAX_AGE", "600")),
        conn_health_checks=True,
    )
}

if str(DATABASES["default"].get("PORT")) == "6543" or env_bool("DATABASE_TRANSACTION_POOLER"):
    # Supabase's transaction-mode pooler (port 6543) gives every transaction a different
    # server connection, so nothing may be kept on the connection between requests.
    DATABASES["default"]["DISABLE_SERVER_SIDE_CURSORS"] = True
    DATABASES["default"]["CONN_MAX_AGE"] = 0
    DATABASES["default"].setdefault("OPTIONS", {})["prepare_threshold"] = None

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# --- Auth: API callers are Supabase Auth users; Django's own auth is admin-only ---

AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {"NAME": "django.contrib.auth.password_validation.MinimumLengthValidator"},
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

SUPABASE_URL = env("SUPABASE_URL").rstrip("/")
SUPABASE_JWT_SECRET = env("SUPABASE_JWT_SECRET")  # legacy HS256 projects only
SUPABASE_JWKS_URL = env("SUPABASE_JWKS_URL") or (
    f"{SUPABASE_URL}/auth/v1/.well-known/jwks.json" if SUPABASE_URL else ""
)
SUPABASE_JWT_AUDIENCE = "authenticated"
SUPABASE_JWT_ISSUER = f"{SUPABASE_URL}/auth/v1" if SUPABASE_URL else None
# Service-role key for the Supabase Admin API (account deletion). Server-side only, never in the app.
SUPABASE_SERVICE_ROLE_KEY = env("SUPABASE_SERVICE_ROLE_KEY")
# Sign in with Apple's REST API: revoking the person's Apple tokens on DELETE /api/me/. Server-side
# only. The private key is the `.p8` file's contents; a value pasted with literal `\n` escapes
# (one-line environment editors) is accepted too. Empty settings skip the revocation with a warning.
APPLE_TEAM_ID = env("APPLE_TEAM_ID")
APPLE_CLIENT_ID = env("APPLE_CLIENT_ID", "com.plandit.app")
APPLE_SIGNIN_KEY_ID = env("APPLE_SIGNIN_KEY_ID")
APPLE_SIGNIN_PRIVATE_KEY = env("APPLE_SIGNIN_PRIVATE_KEY").replace("\\n", "\n")
# GET /api/metrics/ (aggregate usage for the course staff) holds counts only, never names, emails or
# ids. It's public by default, so the course staff's tools can read it with no key. METRICS_PUBLIC=0
# requires METRICS_API_KEY again; with that and an empty key, the endpoint is off.
METRICS_PUBLIC = env_bool("METRICS_PUBLIC", True)
METRICS_API_KEY = env("METRICS_API_KEY")

REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": ["plandit.core.auth.SupabaseJWTAuthentication"],
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.IsAuthenticated"],
    "DEFAULT_RENDERER_CLASSES": ["rest_framework.renderers.JSONRenderer"],
    "DEFAULT_PARSER_CLASSES": ["rest_framework.parsers.JSONParser"],
    "DEFAULT_THROTTLE_RATES": {
        "anon": "60/min",
        "user": "600/min",
        "waitlist": "10/min",
        "events": "120/min",
        "metrics": "30/min",
        "friend_search": "60/min",
        "friend_requests": "60/hour",
    },
    "COERCE_DECIMAL_TO_STRING": False,
}
if DEBUG:
    REST_FRAMEWORK["DEFAULT_RENDERER_CLASSES"].append("rest_framework.renderers.BrowsableAPIRenderer")

# --- CORS: only the marketing site calls the API from a browser (the waitlist form) ---

# --- Shared plan links: plandit.app/p/<slug> once the site forwards /p/ to this API; blank = this host ---

SHARE_BASE_URL = env("SHARE_BASE_URL", "")
# Friends' input links (plandit.app/g/<slug>) have their own setting, also blank = this host, so /p/
# can move to the site before it forwards /g/ and /static/plans/ here.
REQUEST_BASE_URL = env("REQUEST_BASE_URL", "")
# Group plan invites (plandit.app/j/<token>) too, blank = this host, so they can move on their own once
# the site forwards /j/ and /static/shares/ here.
INVITE_BASE_URL = env("INVITE_BASE_URL", "")

CORS_ALLOWED_ORIGINS = env_list("CORS_ALLOWED_ORIGINS", "https://plandit.app,https://www.plandit.app")
CORS_ALLOW_ALL_ORIGINS = DEBUG
CORS_URLS_REGEX = r"^/api/.*$"

# --- Behind a TLS-terminating proxy in every deployed environment ---

# The proxy also passes the client's address in X-Forwarded-For. plandit.core.public_forms.client_ip
# reads that header only when this is on; without a proxy in front, anyone could set it.
BEHIND_TRUSTED_PROXY = not DEBUG
# How many X-Forwarded-For entries, counted from the right, our own proxies added, the client's
# address included: plandit.core.public_forms.client_ip uses the entry this far from the right.
# Entries further left are whatever the client sent. Public reports of Render's chain show
# "<client-sent>, <client>, <Cloudflare edge>, <Render internal>", so the default is 3. Measured on
# our service on November 22, 2026: plain and forged requests alike put the client 3 from the right.
TRUSTED_PROXY_HOPS = int(env("TRUSTED_PROXY_HOPS", "3"))
if BEHIND_TRUSTED_PROXY:
    SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
    SESSION_COOKIE_SECURE = True
    CSRF_COOKIE_SECURE = True

# --- Plandit ----------------------------------------------------------------

# Dotted path to the class that turns post text into a Place. Swap for an LLM + places API later.
PLANDIT_PLACE_MATCHER = env("PLANDIT_PLACE_MATCHER", "plandit.saved.extraction.NameMatcher")
PLANDIT_OEMBED_TIMEOUT_SECONDS = float(env("PLANDIT_OEMBED_TIMEOUT_SECONDS", "5"))
ENSEMBLEDATA_ENABLED = env_bool("ENSEMBLEDATA_ENABLED")
ENSEMBLEDATA_API_TOKEN = env("ENSEMBLEDATA_API_TOKEN")
SOCIAL_PAGE_EXTRACTION_ENABLED = env_bool("SOCIAL_PAGE_EXTRACTION_ENABLED")
SOCIAL_EVIDENCE_THROTTLE_RATE = env("SOCIAL_EVIDENCE_THROTTLE_RATE", "100/day")
SOCIAL_EVIDENCE_CACHE_SECONDS = 300
CACHES = {
    "default": {
        "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
        "LOCATION": "plandit-development-social-evidence",
    },
    # Rate limits on the public forms (plandit.core.public_forms.rate_limited). In the database so
    # every gunicorn worker counts together and the counts survive a restart or a sleep; the table
    # is made by shares/0002 with row level security on. MAX_ENTRIES is raised from 300 because
    # culling a full table deletes live counts, not only expired ones.
    "throttle": {
        "BACKEND": "django.core.cache.backends.db.DatabaseCache",
        "LOCATION": "plandit_throttle_cache",
        "OPTIONS": {"MAX_ENTRIES": 10000},
    },
}

# --- I18N / static ------------------------------------------------------------

LANGUAGE_CODE = "en-us"
TIME_ZONE = "America/New_York"
USE_I18N = True
USE_TZ = True

STATIC_URL = "static/"
STATIC_ROOT = BASE_DIR / "staticfiles"
STORAGES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {"BACKEND": "whitenoise.storage.CompressedStaticFilesStorage"},
}

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {"plain": {"format": "%(asctime)s %(levelname)s %(name)s: %(message)s"}},
    "handlers": {"console": {"class": "logging.StreamHandler", "formatter": "plain"}},
    "root": {"handlers": ["console"], "level": env("LOG_LEVEL", "INFO")},
    "loggers": {"django.request": {"level": "WARNING"}},
}
