# Purpose: To explain the definition for all KPIs and how are they calculated

**Dated: Dec 21, 2026**
**Source:** `raw.*` tables in `data/olist.duckdb`
**File reference:** `sql/02_kpis.sql`

# KPIs Definitions: There are 8 KPIs monthly revenue, orders, average order value, delivery days, % late deliveries, average review score, late and scores. 

## Orders and revenue per month

- **Description** - Number of delivered orders and item revenue, by purchase month.
- **Formula** - Orders: `count(*)` of delivered orders. Revenue: sum of item `price` per order, then summed per month.
- **Source** - `raw.orders` (order_id, order_status, order_purchase_timestamp); `raw.order_items` (price)
- **Filter** - Delivered orders only. Window: January 2017 to August 2018 in the monthly table. No window for the reconciliation check.
- **Log Issues** - 14, 17
- **Notes** - Revenue is item price only. Freight is not revenue, and payments are not used (they include freight and instalment effects). Without a date window the totals are 96,478 orders and 13,221,498.11.

## Average order value

- **Description** - Average revenue per order, per month.
- **Formula** - Total item revenue divided by the number of delivered orders in the same month.
- **Source** - `raw.order_items` (price), `raw.orders`
- **Filter** - Delivered orders only; January 2017 to August 2018.
- **Log Issues** - 14, 17
- **Notes** - The divisor is orders, not item rows. An order with three items is one purchase, so dividing by items would show the price of a single item instead of what a customer spends per order. Across all months the figure is about 137.04.

## Average delivery days

- **Description** - Average number of days from purchase to delivery, per month.
- **Formula** - `avg(date_diff('day', order_purchase_timestamp, order_delivered_customer_date))`
- **Source** - `raw.orders` (order_purchase_timestamp, order_delivered_customer_date)
- **Filter** - Delivered orders that have a delivery date. The 8 delivered orders without one are left out.
- **Log Issues** - 5
- **Notes** - Days are calendar days: `date_diff` counts the midnights between the two timestamps, so an order bought at 23:50 and delivered at 00:10 the next day counts as 1 day. Across all months: 96,470 orders and an average of 12.5 days.

## Late deliveries

- **Description** - Share of orders delivered after the estimated delivery date, per month.
- **Formula** - Orders where `date_diff('day', order_estimated_delivery_date, order_delivered_customer_date) > 0`, divided by orders with a delivery date.
- **Source** - `raw.orders` (order_estimated_delivery_date, order_delivered_customer_date)
- **Filter** - Delivered orders that have a delivery date (the same 96,470 orders as delivery days).
- **Log Issues** - 5
- **Notes** - An order is late only if it arrived on a later calendar day than the estimate. An order delivered on the promised day, even after midnight, counts as on time. Comparing exact timestamps would label 7,826 orders late (8.1%) instead of 6,534 (6.8%); the extra 1,292 are mostly satisfied customers, so the calendar-day rule is used throughout.

## Average review score

- **Description** - Average review score, per month.
- **Formula** - Average the reviews of each order first (`avg(review_score)` per `order_id`), then average those order scores per month.
- **Source** - `raw.order_reviews` (order_id, review_score), joined to delivered orders with a `LEFT JOIN`
- **Filter** - Delivered orders that have at least one review. Orders without a review are counted as delivered orders but not in the average.
- **Log Issues** - 7
- **Notes** - Some orders have more than one review. Averaging reviews directly would give those orders extra weight, so the order-level average comes first. Across delivered orders with a delivery date the average is about 4.2.

## % of 1 and 2 star reviews

- **Description** - Share of reviewed orders whose order score is 2 or below, per month.
- **Formula** - Orders with order score <= 2, divided by orders with a review.
- **Source** - `raw.order_reviews`, joined to delivered orders
- **Filter** - Delivered orders that have at least one review.
- **Log Issues** - 7
- **Notes** - Uses the same order-level score as the average review score, so the two KPIs agree. An order with reviews of 1 and 5 averages 3 and is not counted as low. The percentage is high in February and March 2018 compared with other months; compare with the late-delivery share for those months.

## Late and score

- **Description** - Average review score of late orders compared with on-time orders.
- **Formula** - Order-level review score averaged separately for late and on-time orders (late as defined under Late deliveries).
- **Source** - `raw.orders`, `raw.order_reviews`
- **Filter** - Delivered orders that have a delivery date, with a `LEFT JOIN` to reviews.
- **Log Issues** - 5, 7
- **Notes** - Late: 6,534 orders (6,381 reviewed), average score 2.27. On time: 89,936 orders (89,443 reviewed), average score 4.29. The two groups add up to 96,470. This shows that late orders and low scores go together. It does not show that lateness caused the low scores.


# Rules from Data Quality Log 
- 1. Revenue is the item price on delivered orders only (log issues 14 and 17). Freight is not revenue.
- 2. Delivery metrics use delivered orders with a delivery date. The 8 delivered orders without one are left out (issue 5).
- 3. Trend charts start in January 2017 and leave out September and October 2018, which are partial months (issue 4).
- 4. Reviews: take one score per order first (average the reviews of that order), then average across orders (issue 7).
- 5. Delivered orders only
- 6. The month is the purchase month

## Findings 

| KPI |	Formula	| Source |	Filter | Log Issues | Notes |
| --- | --- | --- | --- | --- | --- |
| `Orders` | count of delivered orders | raw.orders | delivered | 17 | `check: 96,478 in total`|
| `Revenue` | sum of item price per order, then per month | raw.order_items | delivered | 14, 17 | freight is not revenue; `check: 13,221,498.11` | 
| `Average order value` |	revenue ÷ orders	| raw.order_items, raw.orders |	delivered |	14, 17 | divided by orders, `not item rows` |
| `Avg delivery days` |	average of date_diff('day', purchase, delivered) | raw.orders |	delivered, with a delivery date |	5	| calendar days; `96,470 orders; overall 12.5` |
| `% late` | late orders ÷ orders with a delivery date |	raw.orders	| same as above	| 5 |	late = delivered on a later calendar day than the estimate; `6,534 late, 6.8%` |
| `Avg review score` |	average of the per-order average score |	raw.order_reviews |	delivered, reviewed orders | 7 |	order-level average first, because some orders have several reviews - `reviewed order: 95832, Avg review scores: 4.2`|
|`% low reviews` |	orders with score ≤ 2 ÷ reviewed orders |	raw.order_reviews |	delivered, reviewed orders |	7 |	uses the same order-level score `orders: 12237, % low review orders: 12.8%` |
|Late and score| review score averaged for late and on-time orders | raw.orders, raw.order_reviews | delivered orders that have a delivery date | 5, 7 | `Late: 6,534 orders (6,381 reviewed), average score 2.27. On time: 89,936 orders (89,443 reviewed), average score 4.29` |