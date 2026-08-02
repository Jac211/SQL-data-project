#!/usr/bin/env python3
"""
Builds the synthetic Solstice Outdoors dataset that this project analyses.

Everything derives from a single seed, so re-running the script reproduces the
same CSVs. Only the standard library is used.

The generator deliberately injects the kinds of problems that turn up in real
source extracts -- duplicate accounts, inconsistent country codes, impossible
timestamps, internal test orders, orphaned line items. Cleaning those up is the
job of the staging layer in sql/02_staging, and sql/05_tests asserts that the
cleanup worked.

Usage:
    python scripts/generate_data.py [--out data/raw]
"""

from __future__ import annotations

import argparse
import csv
import gzip
import io
import math
import random
from datetime import date, datetime, timedelta
from pathlib import Path

SEED = 20240817

# Orders and customers cover two full years. Session tracking was rebuilt in
# Q4 2025 and nothing earlier was backfilled, so the clickstream only covers
# the last quarter and the funnel analysis is scoped accordingly.
HISTORY_START = date(2024, 1, 1)
HISTORY_END = date(2025, 12, 31)
EVENTS_START = date(2025, 10, 1)

N_CUSTOMERS = 12000
N_PRODUCTS = 320

CATEGORIES = {
    # category: (share of catalogue, price range, gross margin, return rate)
    "Tents & Shelters": (0.10, (139, 749), 0.38, 0.055),
    "Sleeping Bags": (0.09, (89, 529), 0.40, 0.060),
    "Backpacks": (0.12, (69, 399), 0.44, 0.075),
    "Footwear": (0.14, (74, 289), 0.42, 0.190),
    "Apparel": (0.20, (29, 349), 0.62, 0.165),
    "Cookware": (0.11, (19, 189), 0.45, 0.045),
    "Navigation": (0.08, (49, 549), 0.36, 0.050),
    "Accessories": (0.16, (7, 99), 0.58, 0.035),
}

SUBCATEGORIES = {
    "Tents & Shelters": ["Backpacking Tent", "Family Tent", "Tarp", "Bivy"],
    "Sleeping Bags": ["Down Bag", "Synthetic Bag", "Quilt", "Sleeping Pad"],
    "Backpacks": ["Daypack", "Multi-day Pack", "Hydration Pack", "Duffel"],
    "Footwear": ["Hiking Boot", "Trail Runner", "Approach Shoe", "Camp Sandal"],
    "Apparel": ["Insulated Jacket", "Rain Shell", "Base Layer", "Trousers", "Socks"],
    "Cookware": ["Stove", "Cook Set", "Water Filter", "Bottle"],
    "Navigation": ["GPS Unit", "Headlamp", "Compass", "Satellite Messenger"],
    "Accessories": ["Trekking Poles", "Dry Bag", "First Aid", "Repair Kit", "Gaiters"],
}

# Complementary categories get a co-purchase boost so basket analysis has
# something real to find.
COMPLEMENTS = {
    "Tents & Shelters": ["Sleeping Bags", "Cookware"],
    "Sleeping Bags": ["Tents & Shelters", "Accessories"],
    "Backpacks": ["Accessories", "Navigation"],
    "Footwear": ["Apparel", "Accessories"],
    "Apparel": ["Footwear", "Accessories"],
    "Cookware": ["Tents & Shelters", "Accessories"],
    "Navigation": ["Backpacks", "Accessories"],
    "Accessories": ["Backpacks", "Footwear"],
}

# channel: (acquisition share, target CAC in USD, repeat propensity, AOV index)
CHANNELS = {
    "paid_social": (0.24, 110.0, 0.31, 0.85),
    "paid_search": (0.20, 81.0, 0.47, 1.00),
    "organic_search": (0.18, 0.0, 0.55, 1.05),
    "direct": (0.13, 0.0, 0.53, 1.05),
    "affiliate": (0.10, 52.0, 0.34, 0.82),
    "display": (0.08, 116.0, 0.26, 0.90),
    "referral": (0.07, 0.0, 0.62, 1.15),
}

PAID_CHANNELS = {
    # channel: (cost per click, click-through rate, campaign names)
    "paid_social": (0.78, 0.011, ["prospecting_broad", "retargeting_30d", "lookalike_1pct"]),
    "paid_search": (1.65, 0.052, ["brand", "nonbrand_generic", "shopping_feed"]),
    "affiliate": (0.95, 0.028, ["gear_review_blogs", "cashback_network"]),
    "display": (0.55, 0.0035, ["programmatic_run_of_network", "seasonal_awareness"]),
}

COUNTRIES = {
    # country: (share, currency, local price multiplier, base delivery days)
    "United States": (0.46, "USD", 1.00, 3.2),
    "United Kingdom": (0.14, "GBP", 0.82, 3.6),
    "Canada": (0.12, "CAD", 1.36, 4.4),
    "Germany": (0.12, "EUR", 0.94, 4.1),
    "France": (0.09, "EUR", 0.94, 4.5),
    "Australia": (0.07, "AUD", 1.52, 5.8),
}

# Promised delivery window per country, used to flag late deliveries.
SLA_DAYS = {
    "United States": 5,
    "United Kingdom": 5,
    "Canada": 7,
    "Germany": 6,
    "France": 6,
    "Australia": 9,
}

FX_BASE = {"USD": 1.0, "GBP": 1.262, "EUR": 1.081, "CAD": 0.734, "AUD": 0.657}

# A regional carrier switch degraded delivery times in mainland Europe.
CARRIER_INCIDENT = (date(2025, 9, 15), date(2025, 11, 30), {"Germany", "France"})

# Step-to-step conversion of the browsing funnel, per device:
#   product_view | session, add_to_cart | product_view,
#   checkout_start | add_to_cart, purchase | checkout_start
# Checkout completion on Android sits well below every other device.
FUNNEL_RATES = {
    "desktop":    (0.46, 0.19, 0.47, 0.71),
    "mobile_web": (0.43, 0.17, 0.44, 0.62),
    "ios":        (0.52, 0.24, 0.55, 0.74),
    "android":    (0.50, 0.23, 0.53, 0.48),
}

RETURN_REASONS = [
    ("size or fit", 0.42),
    ("changed mind", 0.22),
    ("not as described", 0.15),
    ("arrived damaged", 0.12),
    ("arrived too late", 0.09),
]

FIRST_NAMES = [
    "Alice", "Ben", "Chloe", "Daniel", "Elena", "Felix", "Grace", "Hugo", "Iris",
    "Jonas", "Katie", "Liam", "Maya", "Noah", "Olivia", "Priya", "Quentin",
    "Rosa", "Samuel", "Tara", "Ulrich", "Vera", "Wesley", "Ximena", "Yusuf",
    "Zoe", "Amir", "Beatrix", "Caleb", "Dana", "Emil", "Farah", "Gabriel",
    "Hannah", "Ines", "Jasper", "Klara", "Lucas", "Marta", "Nils",
]

LAST_NAMES = [
    "Adler", "Barnes", "Castillo", "Duarte", "Eriksson", "Fontaine", "Garcia",
    "Hovland", "Ibrahim", "Jensen", "Kowalski", "Lindqvist", "Moreau", "Novak",
    "Okafor", "Petrov", "Quinn", "Rossi", "Silva", "Tanaka", "Ueda", "Vargas",
    "Whitfield", "Xu", "Yilmaz", "Zambrano", "Aldridge", "Bertrand", "Cho",
    "Delgado", "Engel", "Ferreira", "Grimaldi", "Haas", "Ivanov", "Joubert",
]

ORDER_CHANNELS = [("web", 0.68), ("ios", 0.19), ("android", 0.13)]

rng = random.Random(SEED)


# --------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------

def weighted_choice(pairs):
    """Pick a key from [(key, weight), ...] or {key: weight}."""
    items = list(pairs.items()) if isinstance(pairs, dict) else list(pairs)
    total = sum(w for _, w in items)
    threshold = rng.random() * total
    running = 0.0
    for key, weight in items:
        running += weight
        if running >= threshold:
            return key
    return items[-1][0]


def daterange(start: date, end: date):
    current = start
    while current <= end:
        yield current
        current += timedelta(days=1)


def seasonality(d: date) -> float:
    """Demand multiplier: outdoor gear peaks in spring and again for gifting."""
    monthly = {1: 0.72, 2: 0.78, 3: 0.95, 4: 1.18, 5: 1.24, 6: 1.12,
               7: 1.02, 8: 0.98, 9: 1.05, 10: 1.10, 11: 1.42, 12: 1.30}
    factor = monthly[d.month]
    if d.month == 11 and 24 <= d.day <= 30:
        factor *= 2.4  # Black Friday week
    return factor


def growth(d: date) -> float:
    """Business grew steadily across the two years, with a plateau in H2 2025."""
    elapsed = (d - HISTORY_START).days / max((HISTORY_END - HISTORY_START).days, 1)
    return 0.62 + 1.05 * min(elapsed, 0.78) / 0.78 * (1 - 0.25 * max(elapsed - 0.78, 0))


def time_on(d: date) -> datetime:
    """Attach a plausible time of day: lunchtime bump, evening peak."""
    hour = weighted_choice([
        (7, 2), (8, 4), (9, 6), (10, 7), (11, 8), (12, 10), (13, 9), (14, 8),
        (15, 8), (16, 9), (17, 10), (18, 12), (19, 14), (20, 15), (21, 12),
        (22, 8), (23, 4), (0, 2), (1, 1), (6, 1),
    ])
    return datetime(d.year, d.month, d.day, hour, rng.randrange(60), rng.randrange(60))


def money(value: float) -> str:
    return f"{value:.2f}"


def write_csv(path: Path, header, rows):
    """
    Write a gzipped CSV deterministically.

    gzip stores a modification time and the original filename in its header by
    default, so identical data would still produce different bytes on every
    run. Pinning both keeps the committed files stable and lets CI verify that
    the data still matches the generator.
    """
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as raw_file:
        with gzip.GzipFile(fileobj=raw_file, mode="wb", compresslevel=9,
                           mtime=0, filename="") as gz:
            with io.TextIOWrapper(gz, newline="", encoding="utf-8") as fh:
                writer = csv.writer(fh)
                writer.writerow(header)
                writer.writerows(rows)
    size_kb = path.stat().st_size / 1024
    print(f"  {path.name:<26} {len(rows):>7,} rows  {size_kb:>7.0f} KB")


# --------------------------------------------------------------------------
# generators
# --------------------------------------------------------------------------

def build_products():
    products = []
    product_id = 1000
    for category, (share, (low, high), margin, _) in CATEGORIES.items():
        count = max(6, round(N_PRODUCTS * share))
        for _ in range(count):
            product_id += 1
            subcategory = rng.choice(SUBCATEGORIES[category])
            list_price = round(rng.uniform(low, high) / 5) * 5 - 0.01
            unit_cost = round(list_price * (1 - margin) * rng.uniform(0.92, 1.08), 2)
            launched = HISTORY_START - timedelta(days=rng.randrange(0, 900))
            if rng.random() < 0.18:
                launched = HISTORY_START + timedelta(
                    days=rng.randrange(0, (HISTORY_END - HISTORY_START).days - 120)
                )
            discontinued = ""
            if rng.random() < 0.07:
                earliest = launched + timedelta(days=240)
                if earliest < HISTORY_END:
                    discontinued = (
                        earliest + timedelta(days=rng.randrange(0, (HISTORY_END - earliest).days))
                    ).isoformat()
            products.append({
                "product_id": product_id,
                "sku": f"{category[:3].upper()}-{subcategory[:2].upper()}-{product_id}",
                "product_name": f"{rng.choice(['Summit', 'Cirrus', 'Basalt', 'Aurora', 'Ridgeline', 'Tundra', 'Meridian', 'Alder', 'Kestrel', 'Vantage'])} {subcategory}",
                "category": category,
                "subcategory": subcategory,
                "unit_cost": unit_cost,
                "list_price": list_price,
                "launched_on": launched,
                "discontinued_on": discontinued,
                # Popularity is heavily skewed so revenue concentrates in a few SKUs.
                "popularity": rng.paretovariate(1.6),
            })
    return products


def build_customers():
    customers = []
    used_emails = set()
    days = (HISTORY_END - HISTORY_START).days

    # Signup dates follow the growth and seasonality curves.
    weights = []
    for d in daterange(HISTORY_START, HISTORY_END):
        weights.append((d, growth(d) * (0.55 + 0.45 * seasonality(d))))
    total_weight = sum(w for _, w in weights)

    for i in range(N_CUSTOMERS):
        signup_day = weighted_choice(weights)
        first = rng.choice(FIRST_NAMES)
        last = rng.choice(LAST_NAMES)
        email = f"{first.lower()}.{last.lower()}{rng.randrange(1, 9999)}@example.com"
        while email in used_emails:
            email = f"{first.lower()}.{last.lower()}{rng.randrange(1, 9999)}@example.com"
        used_emails.add(email)
        country = weighted_choice({k: v[0] for k, v in COUNTRIES.items()})
        customers.append({
            "customer_id": 500000 + i,
            "email": email,
            "first_name": first,
            "last_name": last,
            "signup_ts": time_on(signup_day),
            "country": country,
            "acquisition_channel": weighted_choice({k: v[0] for k, v in CHANNELS.items()}),
            "birth_year": rng.randrange(1955, 2006),
            "marketing_opt_in": rng.random() < 0.63,
            "is_internal": False,
        })

    # Internal QA accounts that were never excluded from the source extract.
    for i in range(38):
        signup_day = HISTORY_START + timedelta(days=rng.randrange(0, days))
        customers.append({
            "customer_id": 900000 + i,
            "email": f"qa.tester{i}@solstice-internal.test",
            "first_name": "QA",
            "last_name": f"Tester{i}",
            "signup_ts": time_on(signup_day),
            "country": "United States",
            "acquisition_channel": "direct",
            "birth_year": 1990,
            "marketing_opt_in": False,
            "is_internal": True,
        })

    return customers, total_weight


def build_fx_rates():
    rows = []
    level = dict(FX_BASE)
    for d in daterange(HISTORY_START, HISTORY_END):
        for currency, base in FX_BASE.items():
            if currency == "USD":
                rows.append((d.isoformat(), currency, "1.000000"))
                continue
            # Mean-reverting random walk around the base level.
            drift = (base - level[currency]) * 0.03
            level[currency] += drift + rng.gauss(0, base * 0.0035)
            rows.append((d.isoformat(), currency, f"{level[currency]:.6f}"))
    return rows


def pick_product(products, category=None):
    pool = products if category is None else [p for p in products if p["category"] == category]
    if not pool:
        pool = products
    return weighted_choice([(p["product_id"], p["popularity"]) for p in pool])


def build_orders(customers, products):
    by_id = {p["product_id"]: p for p in products}
    orders, items, returns = [], [], []
    order_id = 7000000
    item_id = 40000000
    return_id = 90000

    for customer in customers:
        channel = customer["acquisition_channel"]
        _, _, repeat_base, aov_index = CHANNELS[channel]
        country = customer["country"]
        _, currency, price_multiplier, base_delivery = COUNTRIES[country]
        signup = customer["signup_ts"].date()

        # Internal accounts place a handful of oversized test orders.
        if customer["is_internal"]:
            for _ in range(rng.randrange(1, 5)):
                order_day = signup + timedelta(days=rng.randrange(0, 400))
                if order_day > HISTORY_END:
                    continue
                order_id += 1
                orders.append({
                    "order_id": order_id, "customer_id": customer["customer_id"],
                    "ordered_at": time_on(order_day), "status": "delivered",
                    "order_channel": "web", "promo_code": "TESTONLY",
                    "currency": currency, "shipping_country": country,
                    "shipping_cost": 0.0,
                    "shipped_at": time_on(order_day + timedelta(days=1)),
                    "delivered_at": time_on(order_day + timedelta(days=3)),
                })
                item_id += 1
                product = by_id[pick_product(products)]
                items.append({
                    "order_item_id": item_id, "order_id": order_id,
                    "product_id": product["product_id"], "quantity": rng.randrange(40, 99),
                    "unit_price": round(product["list_price"] * price_multiplier, 2),
                    "discount_amount": 0.0,
                })
            continue

        order_day = signup + timedelta(days=int(abs(rng.gauss(0, 9))))
        sequence = 0

        while order_day <= HISTORY_END:
            # Reject low-season dates a couple of times to create seasonality.
            for _ in range(2):
                if rng.random() < min(seasonality(order_day) / 1.45, 1.0):
                    break
                order_day += timedelta(days=rng.randrange(7, 26))
            if order_day > HISTORY_END:
                break

            sequence += 1
            order_id += 1
            is_promo_week = order_day.month == 11 and 24 <= order_day.day <= 30
            is_spring_sale = order_day.month == 4 and 10 <= order_day.day <= 20

            # Status: a slice of recent orders is still in flight.
            days_to_end = (HISTORY_END - order_day).days
            if rng.random() < 0.025:
                status = "cancelled"
            elif days_to_end <= 2:
                status = "placed"
            elif days_to_end <= 6:
                status = rng.choice(["shipped", "delivered"])
            else:
                status = "delivered"

            ship_lag = rng.choice([0, 1, 1, 2, 3])
            delivery_days = max(1.0, rng.gauss(base_delivery, base_delivery * 0.28))
            incident_start, incident_end, incident_countries = CARRIER_INCIDENT
            if country in incident_countries and incident_start <= order_day <= incident_end:
                delivery_days += rng.uniform(3.0, 9.5)

            shipped_at = ""
            delivered_at = ""
            delivered_day = None
            if status in ("shipped", "delivered"):
                shipped_at = time_on(order_day + timedelta(days=ship_lag))
            if status == "delivered":
                delivered_day = order_day + timedelta(days=ship_lag + round(delivery_days))
                if delivered_day > HISTORY_END:
                    delivered_day = HISTORY_END
                delivered_at = time_on(delivered_day)

            is_late = bool(
                delivered_day and (delivered_day - order_day).days > SLA_DAYS[country]
            )

            promo_code = ""
            discount_rate = 0.0
            if is_promo_week:
                promo_code, discount_rate = "BF25", rng.uniform(0.18, 0.32)
            elif is_spring_sale:
                promo_code, discount_rate = "SPRING15", rng.uniform(0.10, 0.20)
            elif sequence == 1 and rng.random() < 0.45:
                promo_code, discount_rate = "WELCOME10", 0.10
            elif rng.random() < 0.12:
                promo_code, discount_rate = "GEARUP5", 0.05
            if channel == "affiliate":
                discount_rate = max(discount_rate, rng.uniform(0.10, 0.22))
                promo_code = promo_code or "PARTNER10"

            order_channel = weighted_choice(ORDER_CHANNELS)

            basket_size = weighted_choice(
                [(1, 0.34), (2, 0.28), (3, 0.18), (4, 0.11), (5, 0.06), (6, 0.03)]
            )
            if is_promo_week:
                basket_size = min(basket_size + rng.randrange(0, 2), 7)

            anchor = by_id[pick_product(products)]
            chosen = [anchor]
            for _ in range(basket_size - 1):
                if rng.random() < 0.55:
                    category = rng.choice(COMPLEMENTS[anchor["category"]])
                    chosen.append(by_id[pick_product(products, category)])
                else:
                    chosen.append(by_id[pick_product(products)])

            order_gross = 0.0
            for product in chosen:
                # Respect the product lifecycle: nothing sells before launch or
                # after it has been discontinued.
                if product["launched_on"] > order_day:
                    continue
                if product["discontinued_on"] and date.fromisoformat(
                    product["discontinued_on"]
                ) < order_day:
                    continue
                item_id += 1
                quantity = 1 if product["category"] != "Accessories" else weighted_choice(
                    [(1, 0.7), (2, 0.22), (3, 0.08)]
                )
                local_price = round(product["list_price"] * price_multiplier * aov_index, 2)
                discount = round(local_price * quantity * discount_rate, 2)
                order_gross += local_price * quantity - discount
                items.append({
                    "order_item_id": item_id, "order_id": order_id,
                    "product_id": product["product_id"], "quantity": quantity,
                    "unit_price": local_price, "discount_amount": discount,
                    "_category": product["category"], "_status": status,
                    "_delivered_day": delivered_day, "_late": is_late,
                })

            if order_gross == 0:
                continue

            free_shipping_threshold = 75 * price_multiplier
            shipping_cost = 0.0 if order_gross >= free_shipping_threshold else round(
                rng.uniform(4.95, 12.95) * price_multiplier, 2
            )

            orders.append({
                "order_id": order_id, "customer_id": customer["customer_id"],
                "ordered_at": time_on(order_day), "status": status,
                "order_channel": order_channel, "promo_code": promo_code,
                "currency": currency,
                "shipping_country": country if rng.random() > 0.015 else rng.choice(list(COUNTRIES)),
                "shipping_cost": shipping_cost,
                "shipped_at": shipped_at, "delivered_at": delivered_at,
            })

            # Probability of coming back, dampened by a late delivery on this
            # order and by the natural decay of purchase frequency.
            repeat_p = repeat_base * (0.86 ** (sequence - 1))
            if sequence >= 3:
                repeat_p += 0.08
            if is_late:
                repeat_p *= 0.65
            if status == "cancelled":
                repeat_p *= 0.8
            if rng.random() > repeat_p:
                break

            gap_median = 55 * (0.82 if channel in ("referral", "organic_search") else 1.0)
            gap = rng.lognormvariate(math.log(gap_median), 0.62)
            order_day = order_day + timedelta(days=max(3, int(gap)))

    # Returns are generated from delivered items, weighted by category.
    for item in items:
        if item.get("_status") != "delivered" or not item.get("_delivered_day"):
            continue
        category = item.get("_category")
        if category is None:
            continue
        rate = CATEGORIES[category][3]
        if item.get("_late"):
            rate *= 1.6
        if rng.random() > rate:
            continue
        delivered_day = item["_delivered_day"]
        returned_day = delivered_day + timedelta(days=rng.randrange(2, 26))
        if returned_day > HISTORY_END:
            continue
        return_id += 1
        gross = item["unit_price"] * item["quantity"] - item["discount_amount"]
        partial = rng.random() < 0.12
        reason = weighted_choice(RETURN_REASONS) if not item.get("_late") else weighted_choice(
            RETURN_REASONS + [("arrived too late", 1.4)]
        )
        returns.append({
            "return_id": return_id, "order_item_id": item["order_item_id"],
            "returned_at": time_on(returned_day), "reason": reason,
            "refund_amount": round(gross * (rng.uniform(0.4, 0.7) if partial else 1.0), 2),
        })

    return orders, items, returns


def build_web_events(customers, orders, products):
    """
    Clickstream for the Q4 2025 tracking window.

    Converting sessions are reconstructed from real orders. The rest of the
    funnel is then sized backwards from those purchases using FUNNEL_RATES, so
    the drop-off between each step is realistic per device and the overall
    session conversion rate lands where a mid-size retailer's would.
    """
    by_customer = {c["customer_id"]: c for c in customers}
    real_customers = [c for c in customers if not c["is_internal"]]
    events = []
    event_id = 300000000
    session_id = 8000000

    def add(session, customer_id, ts, event_type, device, channel, campaign, product_id=""):
        nonlocal event_id
        event_id += 1
        source = {"organic_search": "google", "direct": "(direct)", "referral": "partner_site"}.get(
            channel, channel
        )
        medium = "organic" if channel in ("organic_search",) else (
            "none" if channel == "direct" else "cpc" if channel.startswith("paid") else channel
        )
        events.append((
            event_id, session, customer_id, ts.strftime("%Y-%m-%d %H:%M:%S"), event_type,
            device, source, medium, campaign, product_id,
        ))

    def campaign_for(channel):
        if channel in PAID_CHANNELS:
            return rng.choice(PAID_CHANNELS[channel][2])
        return ""

    def device_for(order_channel):
        if order_channel in ("ios", "android"):
            return order_channel
        return weighted_choice([("desktop", 0.55), ("mobile_web", 0.45)])

    purchases_by_device = {device: 0 for device in FUNNEL_RATES}

    # Converting sessions, reconstructed backwards from each order.
    for order in orders:
        order_day = order["ordered_at"].date()
        if order_day < EVENTS_START or order["status"] == "cancelled":
            continue
        customer = by_customer.get(order["customer_id"])
        if customer is None or customer["is_internal"]:
            continue
        session_id += 1
        channel = customer["acquisition_channel"]
        campaign = campaign_for(channel)
        device = device_for(order["order_channel"])
        purchases_by_device[device] += 1
        ts = order["ordered_at"] - timedelta(minutes=rng.randrange(6, 40))
        for _ in range(rng.randrange(1, 4)):
            add(session_id, customer["customer_id"], ts, "page_view", device, channel, campaign)
            ts += timedelta(seconds=rng.randrange(20, 180))
        for _ in range(rng.randrange(1, 5)):
            add(session_id, customer["customer_id"], ts, "product_view", device, channel,
                campaign, pick_product(products))
            ts += timedelta(seconds=rng.randrange(25, 240))
        for _ in range(rng.randrange(1, 3)):
            add(session_id, customer["customer_id"], ts, "add_to_cart", device, channel,
                campaign, pick_product(products))
            ts += timedelta(seconds=rng.randrange(15, 120))
        add(session_id, customer["customer_id"], ts, "checkout_start", device, channel, campaign)
        add(session_id, customer["customer_id"], order["ordered_at"], "purchase", device,
            channel, campaign)

    # Traffic days are weighted by the same seasonality curve as orders, so the
    # Black Friday spike shows up in sessions as well as revenue.
    window = [(d, seasonality(d)) for d in daterange(EVENTS_START, HISTORY_END)]

    def non_converting_session(device, depth):
        """Emit one session that stops at `depth` (1 = bounce, 4 = abandoned checkout)."""
        nonlocal session_id
        session_id += 1
        day = weighted_choice(window)
        customer = rng.choice(real_customers) if rng.random() < 0.38 else None
        customer_id = customer["customer_id"] if customer else ""
        channel = customer["acquisition_channel"] if customer else weighted_choice(
            {k: v[0] for k, v in CHANNELS.items()}
        )
        campaign = campaign_for(channel)
        ts = time_on(day)

        add(session_id, customer_id, ts, "page_view", device, channel, campaign)
        if depth == 1:
            return
        ts += timedelta(seconds=rng.randrange(10, 200))
        for _ in range(rng.randrange(1, 4)):
            add(session_id, customer_id, ts, "product_view", device, channel, campaign,
                pick_product(products))
            ts += timedelta(seconds=rng.randrange(20, 260))
        if depth == 2:
            return
        add(session_id, customer_id, ts, "add_to_cart", device, channel, campaign,
            pick_product(products))
        ts += timedelta(seconds=rng.randrange(20, 150))
        if depth == 3:
            return
        add(session_id, customer_id, ts, "checkout_start", device, channel, campaign)

    # Size each step of the funnel backwards from the purchases we already have.
    for device, (pv_rate, atc_rate, checkout_rate, complete_rate) in FUNNEL_RATES.items():
        purchases = purchases_by_device[device]
        if purchases == 0:
            continue
        checkouts = round(purchases / complete_rate)
        add_to_carts = round(checkouts / checkout_rate)
        product_views = round(add_to_carts / atc_rate)
        sessions = round(product_views / pv_rate)

        for _ in range(checkouts - purchases):
            non_converting_session(device, 4)
        for _ in range(add_to_carts - checkouts):
            non_converting_session(device, 3)
        for _ in range(product_views - add_to_carts):
            non_converting_session(device, 2)
        for _ in range(sessions - product_views):
            non_converting_session(device, 1)

    events.sort(key=lambda e: e[3])
    return events


def build_marketing_spend(customers):
    """Spend is derived from signups so that CAC lands near each channel target."""
    signups = {}
    for customer in customers:
        if customer["is_internal"]:
            continue
        key = (customer["signup_ts"].date(), customer["acquisition_channel"])
        signups[key] = signups.get(key, 0) + 1

    rows = []
    for day in daterange(HISTORY_START, HISTORY_END):
        for channel, (cpc, ctr, campaigns) in PAID_CHANNELS.items():
            acquired = signups.get((day, channel), 0)
            target_cac = CHANNELS[channel][1]
            # Baseline spend continues even on days with no signups.
            daily_cost = max(acquired * target_cac * rng.uniform(0.75, 1.3), target_cac * 0.9)
            daily_cost *= 0.85 + 0.3 * seasonality(day) / 1.2
            weights = [rng.uniform(0.6, 1.4) for _ in campaigns]
            total_weight = sum(weights)
            for campaign, weight in zip(campaigns, weights):
                cost = round(daily_cost * weight / total_weight, 2)
                clicks = max(1, int(cost / cpc))
                impressions = int(clicks / ctr)
                rows.append((day.isoformat(), channel, campaign, money(cost), impressions, clicks))
    return rows


# --------------------------------------------------------------------------
# serialisation, including the deliberate defects
# --------------------------------------------------------------------------

def customer_rows(customers):
    variants = ["United States", "united states", "  United States", "USA", "US"]
    rows = []
    for customer in customers:
        country = customer["country"]
        if country == "United States" and rng.random() < 0.06:
            country = rng.choice(variants)
        elif rng.random() < 0.03:
            country = f" {country.upper()} "
        rows.append([
            customer["customer_id"], customer["email"], customer["first_name"],
            customer["last_name"], customer["signup_ts"].strftime("%Y-%m-%d %H:%M:%S"),
            country, customer["acquisition_channel"], customer["birth_year"],
            "true" if customer["marketing_opt_in"] else "false",
        ])

    # Accounts that were created twice, once with a differently-cased email.
    real = [c for c in customers if not c["is_internal"]]
    for customer in rng.sample(real, 90):
        duplicate_id = customer["customer_id"] + 400000
        later = customer["signup_ts"] + timedelta(days=rng.randrange(1, 200))
        if later.date() > HISTORY_END:
            continue
        rows.append([
            duplicate_id, customer["email"].upper(), customer["first_name"],
            customer["last_name"], later.strftime("%Y-%m-%d %H:%M:%S"),
            customer["country"], customer["acquisition_channel"],
            customer["birth_year"], "false",
        ])
    rng.shuffle(rows)
    return rows


def order_rows(orders):
    rows = []
    for order in orders:
        shipping_country = order["shipping_country"]
        if rng.random() < 0.012:
            shipping_country = ""
        shipped = order["shipped_at"]
        delivered = order["delivered_at"]
        # Timestamps that came back out of order from the fulfilment system.
        if delivered and shipped and rng.random() < 0.004:
            shipped, delivered = delivered, shipped
        rows.append([
            order["order_id"], order["customer_id"],
            order["ordered_at"].strftime("%Y-%m-%d %H:%M:%S"), order["status"],
            order["order_channel"], order["promo_code"], order["currency"],
            shipping_country, money(order["shipping_cost"]),
            shipped.strftime("%Y-%m-%d %H:%M:%S") if shipped else "",
            delivered.strftime("%Y-%m-%d %H:%M:%S") if delivered else "",
        ])
    return rows


def item_rows(items):
    rows = []
    for item in items:
        quantity = item["quantity"]
        if rng.random() < 0.0015:
            quantity = rng.choice([0, -1, -2])
        rows.append([
            item["order_item_id"], item["order_id"], item["product_id"], quantity,
            money(item["unit_price"]), money(item["discount_amount"]),
        ])

    # Line items whose parent order never made it into the extract.
    max_item_id = max(item["order_item_id"] for item in items)
    for i in range(25):
        source = rng.choice(items)
        rows.append([
            max_item_id + 1 + i, 6000000 + i, source["product_id"], 1,
            money(source["unit_price"]), "0.00",
        ])

    # Duplicated rows from a re-run of the extract job.
    for row in rng.sample(rows, 30):
        rows.append(list(row))
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", default="data/raw", help="output directory")
    args = parser.parse_args()
    out = Path(args.out)

    print("Generating Solstice Outdoors dataset")
    products = build_products()
    customers, _ = build_customers()
    orders, items, returns = build_orders(customers, products)
    events = build_web_events(customers, orders, products)
    spend = build_marketing_spend(customers)
    fx = build_fx_rates()

    write_csv(out / "products.csv.gz",
              ["product_id", "sku", "product_name", "category", "subcategory",
               "unit_cost", "list_price", "launched_on", "discontinued_on"],
              [[p["product_id"], p["sku"], p["product_name"], p["category"], p["subcategory"],
                money(p["unit_cost"]), money(p["list_price"]),
                p["launched_on"].isoformat(), p["discontinued_on"]] for p in products])

    write_csv(out / "customers.csv.gz",
              ["customer_id", "email", "first_name", "last_name", "signup_ts", "country",
               "acquisition_channel", "birth_year", "marketing_opt_in"],
              customer_rows(customers))

    write_csv(out / "orders.csv.gz",
              ["order_id", "customer_id", "ordered_at", "status", "order_channel", "promo_code",
               "currency", "shipping_country", "shipping_cost", "shipped_at", "delivered_at"],
              order_rows(orders))

    write_csv(out / "order_items.csv.gz",
              ["order_item_id", "order_id", "product_id", "quantity", "unit_price",
               "discount_amount"],
              item_rows(items))

    write_csv(out / "returns.csv.gz",
              ["return_id", "order_item_id", "returned_at", "reason", "refund_amount"],
              [[r["return_id"], r["order_item_id"],
                r["returned_at"].strftime("%Y-%m-%d %H:%M:%S"), r["reason"],
                money(r["refund_amount"])] for r in returns])

    write_csv(out / "web_events.csv.gz",
              ["event_id", "session_id", "customer_id", "event_ts", "event_type", "device",
               "utm_source", "utm_medium", "utm_campaign", "product_id"],
              events)

    write_csv(out / "marketing_spend.csv.gz",
              ["spend_date", "channel", "campaign", "cost", "impressions", "clicks"], spend)

    write_csv(out / "fx_rates.csv.gz", ["rate_date", "currency", "rate_to_usd"], fx)
    print("Done.")


if __name__ == "__main__":
    main()
