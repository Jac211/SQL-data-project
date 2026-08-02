# Findings

Analysis of Solstice Outdoors, January 2024 to December 2025: 11,572 customers,
17,156 completed orders, $7.35m net revenue and $2.91m gross profit. Every
figure below comes from a query in `sql/04_analysis`, and the query that
produced it is named at the end of each section.

## Summary

- Revenue grew 88% year on year, but almost all of it came from buying new
  customers rather than keeping existing ones. 67% of buyers have ordered
  exactly once.
- Of the four paid channels, only paid search returns more than it costs with
  any margin. Display returns $0.86 of gross profit per dollar spent and has
  absorbed $159,778.
- Android checkout completes at 48% against 74% on iOS. Closing that gap was
  worth roughly $108,000 in Q4 2025 alone.
- A carrier change broke delivery in Germany and France for ten weeks. Late
  deliveries are followed by an 11 percentage point drop in the 90-day reorder
  rate.

## 1. Growth is real, retention is the constraint

Revenue rose from $2.55m in 2024 to $4.80m in 2025, an 88% increase, at a
stable 39.6% gross margin. Order volume nearly doubled, from 6,043 to 11,113.

The composition of that growth is the problem. Repeat orders are 32.5% of
orders and 34.0% of revenue, and 67.3% of customers who have ever bought have
bought exactly once. Pooled across cohorts with a full year of history,
retention looks like this:

| Months after first order | 1 | 2 | 3 | 4 | 6 | 9 | 12 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Customers ordering again | 11.8% | 13.5% | 11.0% | 6.7% | 3.3% | 1.2% | 0.4% |

The peak at month two rather than month one is characteristic of considered
purchases: the median gap to a second order is 48 to 62 days depending on
channel. Anything that reads month-one activity as the retention headline will
understate the business.

The tail is thin. By month six only 3.3% of a cohort is still ordering, so
lifetime value is decided almost entirely in the first two orders. That makes
the second purchase the single most valuable thing to engineer, and it points
at a post-purchase window of roughly 30 to 75 days as where to intervene.

*Queries: `01_monthly_revenue_trend`, `02_cohort_retention`, `08_repeat_purchase_timing`*

## 2. Only one paid channel clearly earns its cost

Measured over a full twelve months per customer, on gross profit rather than
revenue, and only for customers acquired early enough to have a complete
window:

| Channel | Customers | CAC | 12-month profit per customer | Contribution after CAC | Return per $1 |
| --- | --- | --- | --- | --- | --- |
| Referral | 317 | $0 | $492.80 | +$492.80 | — |
| Direct | 568 | $0 | $402.38 | +$402.38 | — |
| Organic search | 768 | $0 | $374.57 | +$374.57 | — |
| Paid search | 892 | $104.75 | $298.18 | +$193.43 | 2.85 |
| Paid social | 1,040 | $139.11 | $163.57 | +$24.46 | 1.18 |
| Affiliate | 428 | $78.29 | $81.83 | +$3.54 | 1.05 |
| Display | 344 | $196.83 | $169.11 | −$27.72 | 0.86 |

Paid social is the largest line in the budget at $369,727, or 43.6% of all paid
spend, and it returns $1.18 of twelve-month gross profit per dollar. Before
overheads. Affiliate is effectively breakeven at 1.05, and its customers arrive
on the deepest discounts, which is why its revenue per customer looks
respectable while its profit does not. Display loses money outright.

The unpaid channels are not free — referral incentives and content production
cost real money that sits outside this dataset — so their true return is lower
than the table implies. What is not in doubt is the ordering: referral
customers are worth roughly three times a display customer and cost less to
acquire.

**Recommendation.** Stop display and move the budget to paid search. On average
returns that swap is worth about $318,000 of additional twelve-month gross
profit on the $159,778 currently going to display. Treat that as a direction
rather than a forecast: it assumes paid search absorbs the extra spend at its
current efficiency, and marginal CAC rises as a channel scales. A staged
increase with CAC monitored weekly would show within a quarter whether the
average holds.

*Queries: `03_ltv_by_acquisition_channel`, `04_marketing_efficiency`*

## 3. Android checkout is losing orders

In Q4 2025, of sessions that reached checkout:

| Device | Sessions | Reached checkout | Purchased | Checkout completion | Session conversion |
| --- | --- | --- | --- | --- | --- |
| iOS | 12,588 | 864 | 639 | 74% | 5.08% |
| Desktop | 45,641 | 1,875 | 1,331 | 71% | 2.92% |
| Mobile web | 51,395 | 1,653 | 1,025 | 62% | 1.99% |
| Android | 15,686 | 956 | 459 | 48% | 2.93% |

Android behaves like the other platforms right up to checkout. It reaches
product views and add-to-cart at rates between desktop and iOS, then loses more
than half of the people who start checking out. A 26 point gap against iOS at
one specific step, with no difference at the steps before it, is the signature
of something broken in that screen rather than a difference in the audience.

If Android completed at the iOS rate, those 956 checkouts would have produced
707 orders instead of 459. At the Q4 average order value of $434 that is about
$108,000 in the quarter.

Two caveats. Q4 is the peak trading quarter, so annualising that number would
overstate it. And some of those people will have finished the purchase later on
another device, where it would be counted as a desktop or mobile web
conversion, so treat $108,000 as an upper bound. It is large enough either way
to justify someone walking through the Android checkout with a payment method
in hand this week.

*Query: `09_checkout_funnel`*

## 4. The carrier change broke mainland Europe for ten weeks

Delivery to Germany and France runs at about 5.5 days against a 6-day promise.
From mid-September to the end of November 2025 it went to this:

| Destination | Month | Avg days | Late orders | Orders with a return |
| --- | --- | --- | --- | --- |
| Germany | Aug 2025 | 5.7 | 32.5% | 19.3% |
| Germany | Oct 2025 | 11.9 | 98.3% | 35.0% |
| Germany | Nov 2025 | 11.1 | 98.0% | 34.0% |
| Germany | Dec 2025 | 5.5 | 23.7% | 14.4% |
| France | Aug 2025 | 5.9 | 41.0% | 19.3% |
| France | Oct 2025 | 12.3 | 96.4% | 29.8% |
| France | Nov 2025 | 11.7 | 99.0% | 24.3% |
| France | Dec 2025 | 6.2 | 40.2% | 8.5% |

Nearly every order missed its promise for two months. No other destination
moved, which points at the European carrier rather than anything upstream in
the warehouse. Service recovered in December, so whatever changed has already
been reversed or worked around — but nothing in the data says anyone noticed at
the time.

The cost shows up twice. Refunds on German and French orders in the incident
window ran at 14.2% of revenue against 9.1% for the rest of 2025, about
$12,600 of additional refunds on 548 orders. And customers whose delivery was
late are markedly less likely to come back:

| | Orders | Reordered within 90 days |
| --- | --- | --- |
| First order, delivered on time | 6,872 | 32.6% |
| First order, delivered late | 2,455 | 21.3% |
| Repeat order, delivered on time | 3,254 | 32.5% |
| Repeat order, delivered late | 1,178 | 21.7% |

An 11 point gap, and it holds for both new and existing customers, which is
some protection against the obvious objection that late orders simply happen to
be the ones from less committed buyers.

This is observational, not an experiment. Late deliveries cluster in specific
countries and months, so some of the gap may belong to those countries and
those months rather than to lateness itself. The consistency across order
position makes a pure composition effect unlikely, but a proper test would
match late and on-time orders within the same country and week.

**Recommendation.** Put delivery time against SLA on the weekly operations
report by destination, with an alert on p90 rather than the mean — the mean was
still under 9 days in September while nearly two thirds of orders were already
late.

*Queries: `11_delivery_performance`, `12_late_delivery_impact`*

## 5. Returns are a category problem, not a company problem

| Category | Revenue | Gross profit | Return rate | Contribution margin | Revenue rank | Profit rank |
| --- | --- | --- | --- | --- | --- | --- |
| Tents & Shelters | $1,950,131 | $606,722 | 5.7% | 31.1% | 1 | 1 |
| Apparel | $1,028,964 | $601,410 | 18.0% | 58.4% | 2 | 2 |
| Accessories | $671,716 | $368,666 | 4.3% | 54.9% | 7 | 3 |
| Footwear | $913,904 | $336,102 | 20.9% | 36.8% | 3 | 4 |
| Sleeping Bags | $876,287 | $308,921 | 6.9% | 35.3% | 4 | 5 |
| Backpacks | $763,127 | $301,710 | 8.9% | 39.5% | 6 | 6 |
| Navigation | $772,363 | $241,813 | 5.2% | 31.3% | 5 | 7 |
| Cookware | $370,316 | $149,091 | 5.8% | 40.3% | 8 | 8 |

Footwear and apparel both return at three to four times the rate of everything
else, and the dominant reason in both is size or fit. The interesting part is
that this does not make them equally bad. Apparel carries a 58.4% contribution
margin, so it absorbs an 18% return rate and still ranks second on profit.
Footwear's margin is 36.8%, so a similar return rate drops it from third on
revenue to fourth on profit.

Accessories make the same point in reverse: seventh on revenue, third on
profit, because almost nothing comes back.

Note that the cost of handling a return — inbound shipping, inspection,
restocking, write-offs on anything unsaleable — is not in this dataset. Every
margin above is therefore a ceiling, and the gap between footwear and apparel
is wider in reality than it looks here.

**Recommendation.** Fit guidance on footwear is worth more than a discount.
Footwear returns 20.9% of units against apparel's 18.0%. Closing that gap
would keep about 186 more pairs a year, worth roughly $12,500 in gross profit
at $67 per kept unit, plus whatever the handling saving turns out to be.

*Query: `06_category_profitability`*

## 6. Revenue is less concentrated than the catalogue suggests

The top 5 SKUs account for 14.7% of gross profit and the top decile — 32
products — accounts for 41.8%. But it takes 141 of 319 products, 44% of the
catalogue, to reach 80% of profit. This is not an 80/20 business.

That cuts both ways. There is no dangerous dependence on a handful of hero
products, but there is also no easy win from culling the tail: the bottom two
deciles, 64 products, still contribute 3.5% of gross profit between them.
Discontinuing them would save on holding cost and complexity, not on any
meaningful revenue line.

*Query: `07_product_revenue_concentration`*

## 7. Cross-category baskets are the strongest affinities

Every pair with a lift above 2.0 crosses category boundaries:

| Pair | Orders with both | Lift | Confidence A→B |
| --- | --- | --- | --- |
| Daypack + GPS Unit | 100 | 2.28 | 10.1% |
| Daypack + Satellite Messenger | 83 | 2.24 | 8.4% |
| Compass + Hydration Pack | 102 | 2.20 | 12.3% |
| Bivy + Down Bag | 63 | 2.20 | 11.1% |
| GPS Unit + Multi-day Pack | 69 | 2.16 | 9.1% |

Packs pull navigation, and shelter pulls sleep systems. Recommendations that
stay inside a category are working against how people actually shop — someone
who has just bought a daypack is over twice as likely as chance to want a GPS
unit, and no more likely than chance to want a second daypack.

The analysis runs at subcategory level deliberately. With 320 SKUs and roughly
12,000 multi-line orders, individual product pairs are too sparse for lift to
be stable, and the top of that list would be noise.

*Query: `10_basket_affinity`*

## What I would do next

- **Segment the second purchase.** RFM puts 35% of customers in "new and
  promising" and only 1.7% in "champions". Knowing which first orders predict a
  second one — category, discount depth, delivery experience — would target the
  retention effort that section 1 says is the main constraint.
- **Test the display cut properly.** Turn it off in one region and hold another
  as a control, rather than trusting an average that assumes efficiency is
  constant.
- **Get return handling costs into the warehouse.** Every margin here is a
  ceiling without them, and the footwear versus apparel comparison in section 5
  depends on exactly that number.
- **Match on confounders for the delivery analysis.** Comparing late and
  on-time orders within the same country and week would turn section 4 from
  suggestive into something worth acting on with confidence.

## Limitations

- The data is synthetic, generated by `scripts/generate_data.py`. The
  relationships in it are ones I put there; the point of the project is the
  modelling and the analysis, not the discovery.
- Clickstream covers Q4 2025 only, so nothing in section 3 can be trended.
- Return handling costs, overheads and the cost of unpaid channels are absent.
- The most recent month understates refunds because its return window has not
  closed. December 2025 margin is provisional.
- Early 2024 comparisons are distorted by the launch ramp: January 2024 has 109
  orders, so year-on-year growth rates for early 2025 are large but not
  meaningful.
