-- Purpose: monthly business KPIs for the Olist customer analytics project.
-- KPIs: orders, revenue, average order value, average delivery days,
--       % late deliveries, average review score, % of 1-2 star reviews.
-- Source: raw.orders, raw.order_items, raw.order_reviews
-- Run:    duckdb -markdown -bail -readonly data/olist.duckdb < sql/02_kpis.sql

-- KPI 1: Orders and revenue per month
With orders_per_month AS (SELECT order_id, sum(price) As total_revenue
FROM raw.order_items
GROUP BY order_id)
SELECT date_trunc('month', order_purchase_timestamp) AS month, 
    Count(DISTINCT raw.orders.order_id) AS total_orders, 
    round(Sum(total_revenue),2) AS total_revenue_received
FROM raw.orders 
JOIN orders_per_month ON raw.orders.order_id = orders_per_month.order_id
WHERE order_status = 'delivered' 
GROUP BY month
ORDER BY month;

-- Another version of KPI 1 query with two CTEs
With order_delivered AS (SELECT order_id, date_trunc('month', order_purchase_timestamp) AS month
FROM raw.orders
where order_status = 'delivered'),

order_revenue AS (SELECT order_id, sum(price) as total_revenue
FROM raw.order_items
GROUP BY order_id)
SELECT month, 
    Count(DISTINCT order_delivered.order_id) AS total_orders, 
    round(Sum(total_revenue),2) AS total_revenue_received
FROM order_delivered
JOIN order_revenue ON order_delivered.order_id = order_revenue.order_id
GROUP BY month
ORDER BY month;

-- KPI 1 Check: totals must match the audit
WITH order_revenue AS (
    SELECT order_id, sum(price) AS revenue
    FROM raw.order_items
    GROUP BY order_id
),
monthly AS (
    SELECT date_trunc('month', order_purchase_timestamp) AS month,
           count(DISTINCT raw.orders.order_id) AS total_orders,
           sum(revenue) AS total_revenue
    FROM raw.orders
    JOIN order_revenue ON raw.orders.order_id = order_revenue.order_id
    WHERE order_status = 'delivered'
    GROUP BY month
)
SELECT sum(total_orders) AS orders_check,
       round(sum(total_revenue), 2) AS revenue_check
FROM monthly;
-- Numbers are matching the audit, so the KPI 1 query is correct. 

-- KPI 2: Average order value
With order_delivered AS (SELECT order_id, date_trunc('month', order_purchase_timestamp) AS month
FROM raw.orders
where order_status = 'delivered'),

order_revenue AS (SELECT order_id, sum(price) as total_revenue
FROM raw.order_items
GROUP BY order_id)

SELECT month, 
    (round(Sum(total_revenue)/Count(DISTINCT order_delivered.order_id),2)) AS average_order_value
FROM order_delivered
JOIN order_revenue ON order_delivered.order_id = order_revenue.order_id
GROUP BY month
ORDER BY month;
-- Reason why the divisor must be orders, not items:an order with three items is still one purchase, 
-- so dividing by item rows would make the average look like the price of one item, 
-- and it would understate what a customer spends per order.

--Check for K2 
With order_delivered AS (SELECT order_id, date_trunc('month', order_purchase_timestamp) AS month
FROM raw.orders
where order_status = 'delivered'),

order_revenue AS (SELECT order_id, sum(price) as total_revenue
FROM raw.order_items
GROUP BY order_id)

SELECT 
    (round(Sum(total_revenue)/Count(DISTINCT order_delivered.order_id),2)) AS average_order_value
FROM order_delivered
JOIN order_revenue ON order_delivered.order_id = order_revenue.order_id;
-- K2 query is good; Average order value of 137.04 (13221498/96478) checks out 

-- KPI 3: Average delivery days (Average days from purchase to delivery, per month,
-- using delivered orders that have a delivery date)

With order_delivery_days AS 
    (SELECT datediff('day', order_purchase_timestamp,order_delivered_customer_date) AS delivery_days,
    date_trunc('month', order_purchase_timestamp) AS month, order_id
FROM raw.orders
WHERE order_status = 'delivered' and order_delivered_customer_date IS NOT NULL)

SELECT month, Count(distinct order_id) AS orders_with_delivery_date, round(Avg(delivery_days),1) AS average_delivery_days
FROM order_delivery_days
GROUP BY month
ORDER BY month;

-- Sanity check for KPI 3: average delivery days
SELECT round(Avg(datediff('day', order_purchase_timestamp,order_delivered_customer_date)),1) AS average_delivery_days, 
    count(distinct order_id) as total_orders_with_delivery_date
FROM raw.orders
WHERE order_status = 'delivered' and order_delivered_customer_date IS NOT NULL;
-- Average delivery days of 12.5 and total orders with delivery dates: 96,478

-- KPI 4: % late deliveries - Share of those orders delivered after the estimated date, per month

With order_late_deliveries AS 
            (SELECT order_id, date_diff('day', order_estimated_delivery_date, order_delivered_customer_date) AS late_order_days,
            date_trunc('month', order_purchase_timestamp) AS month
            FROM raw.orders
            WHERE order_status = 'delivered' and order_delivered_customer_date IS NOT NULL)
SELECT month,
    Count(distinct case when late_order_days > 0 then order_id end) AS total_late_deliveries,
    round(100*count(distinct case when late_order_days > 0 then order_id end)/count(distinct order_id),1) AS percent_late_deliveries
FROM order_late_deliveries
GROUP BY month
ORDER BY month;

-- Check Sanity for KPI 4: % late deliveries
SELECT
    Count(distinct case when datediff('day', order_estimated_delivery_date, order_delivered_customer_date) > 0 then order_id end) AS total_late_deliveries,
    round(100*count(distinct case when datediff('day', order_estimated_delivery_date, order_delivered_customer_date) > 0 then order_id end)/count(distinct order_id),1) AS percent_late_deliveries
FROM raw.orders
WHERE order_status = 'delivered' and order_delivered_customer_date IS NOT NULL;
-- K4 output: % late deliveries per month 6,534 late orders out of 96,470 is 6.77%, which rounds to 6.8, 
-- so the two numbers agree with each other and with your audit's 96,470.

-- KPI 5:  Average review score 
-- (Average score per month: Average the reviews of each order first, then the orders. 
-- Use a LEFT JOIN so orders without a review are not lost from the order count.)

WITH month_wise_reviews AS
    (SELECT date_trunc('month', order_purchase_timestamp) AS month, order_id
    FROM raw.orders
    WHERE order_status = 'delivered'),

order_reviews_avg AS 
    (SELECT order_id, avg(review_score) AS order_score
    FROM raw.order_reviews
    GROUP BY order_id)

SELECT month, 
    count(*) as delivered_orders,
    count(order_reviews_avg.order_id) AS reviewed_orders,
    round(Avg(order_reviews_avg.order_score),1) AS average_review_score
FROM month_wise_reviews
LEFT JOIN order_reviews_avg ON order_reviews_avg.order_id = month_wise_reviews.order_id    
GROUP BY month
ORDER BY month; 

-- SAnity check for KPI 5: Average review score

WITH order_reviews_avg AS 
    (SELECT order_id, avg(review_score) AS order_score
    FROM raw.order_reviews
    GROUP BY order_id)

SELECT 
    count(*) as delivered_orders,
    count(order_reviews_avg.order_id) AS reviewed_orders,
    round(Avg(order_reviews_avg.order_score),1) AS average_review_score
FROM raw.orders
LEFT JOIN order_reviews_avg ON order_reviews_avg.order_id = raw.orders.order_id
WHERE raw.orders.order_status = 'delivered';

-- KPI 6: % of 1 and 2 star reviews (Share of reviewed orders whose order score is 2 or less, per month)
summarize raw.order_reviews;

With month_wise_reviews AS
    (SELECT date_trunc('month', order_purchase_timestamp) AS month, order_id
    FROM raw.orders
    WHERE order_status = 'delivered'),

percentage_scores AS (SELECT order_id, avg(review_score) AS order_score,
FROM raw.order_reviews
GROUP BY order_id)

SELECT month,
    count(*) as delivered_orders,
    Count(order_score) AS reviewed_orders,
    (Count (*) FILTER (WHERE order_score<=2)) AS low_review_orders,
    round(100*(count(*) FILTER (WHERE order_score<=2))/count(*),1) AS percent_low_review_orders
FROM month_wise_reviews
LEFT JOIN percentage_scores ON percentage_scores.order_id = month_wise_reviews.order_id
GROUP BY month
ORDER BY month;

-- Sanity Check 
WITH order_scores AS (
    SELECT order_id, avg(review_score) AS order_score
    FROM raw.order_reviews
    GROUP BY order_id
)
SELECT count(*) AS delivered_orders,
       count(order_score) AS reviewed_orders,
       count(*) FILTER (WHERE order_score <= 2) AS low_review_orders,
       round(100.0 * count(*) FILTER (WHERE order_score <= 2)
             / count(order_score), 1) AS percent_low_review_orders
FROM raw.orders
LEFT JOIN order_scores ON raw.orders.order_id = order_scores.order_id
WHERE order_status = 'delivered';

-- Join all the KPI queries together to get a single table with all the KPIs per month
-- Join K1 to K6 into one query, one row per month, six KPI columns, from January 2017 to August 2018.
-- Check: No duplicate month rows. The orders column must still add up to the K7 total once you include the same months.

-- KPI 8: Combined query for all KPIs
With order_delivered AS (SELECT order_id, 
    date_trunc('month', order_purchase_timestamp) AS purchase_month, 
    datediff('day', order_purchase_timestamp,order_delivered_customer_date) AS delivery_days,
    date_diff('day', order_estimated_delivery_date, order_delivered_customer_date) AS late_order_days,
    order_delivered_customer_date IS NOT NULL AS has_delivery_date
FROM raw.orders
where order_status = 'delivered'
    AND order_purchase_timestamp >= DATE '2017-01-01'
    AND order_purchase_timestamp <  DATE '2018-09-01'
),
order_revenue AS 
    (SELECT order_id, sum(price) as revenue
FROM raw.order_items
GROUP BY order_id),

order_scores AS 
    (SELECT order_id, avg(review_score) AS order_score
FROM raw.order_reviews
GROUP BY order_id)

SELECT purchase_month,
    Count(*) AS total_orders, 
    round(sum(revenue), 2) AS total_revenue,
    round(sum(revenue) / count(*), 2) AS average_order_value,
    round(Avg(delivery_days), 1) AS average_delivery_days,
    count(*) FILTER (WHERE late_order_days > 0) AS late_deliveries,
       round(100.0 * count(*) FILTER (WHERE late_order_days > 0)
             / count(*) FILTER (WHERE has_delivery_date), 1) AS percent_late,
       count(order_score) AS reviewed_orders,
       round(avg(order_score), 2) AS average_review_score,
       count(*) FILTER (WHERE order_score <= 2) AS low_score_orders,
       round(100.0 * count(*) FILTER (WHERE order_score <= 2)
             / count(order_score), 1) AS percent_low_review_orders
FROM order_delivered
JOIN order_revenue ON order_delivered.order_id = order_revenue.order_id
LEFT JOIN order_scores ON order_delivered.order_id = order_scores.order_id
GROUP BY purchase_month
ORDER BY purchase_month;

-- Sanity Check for KPI 8: Combined query for all KPIs

With order_delivered AS 
    (SELECT order_id, 
    date_trunc('month', order_purchase_timestamp) AS purchase_month, 
    datediff('day', order_purchase_timestamp,order_delivered_customer_date) AS delivery_days,
    date_diff('day', order_estimated_delivery_date, order_delivered_customer_date) AS late_order_days,
    order_delivered_customer_date IS NOT NULL AS has_delivery_date
FROM raw.orders
where order_status = 'delivered'
    AND order_purchase_timestamp >= DATE '2017-01-01'
    AND order_purchase_timestamp <  DATE '2018-09-01'
)
SELECT
    Count(distinct purchase_month) AS total_months,
    Count(*) AS total_orders
FROM order_delivered;
-- Total 20 months and 96211 orders and indiidual months data also matches with the previous queries. 

-- KPI 9: Stretch Query - late and score
-- Compare the average review score of late and on-time orders. This links to your first business question

WITH order_delivered AS 
    (SELECT order_id, 
    date_diff('day', order_estimated_delivery_date, order_delivered_customer_date) > 0 AS is_late
FROM raw.orders
WHERE order_status = 'delivered'
    AND order_delivered_customer_date IS NOT NULL
),
order_scores AS 
    (SELECT order_id, 
    avg(review_score) AS order_score
FROM raw.order_reviews 
GROUP BY order_ID
)
SELECT CASE WHEN is_late THEN 'late' ELSE 'on_time' END AS delivery_flag,
       count(*) AS orders,
       count(order_score) AS reviewed_orders,
       round(avg(order_score), 2) AS avg_review_score,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_of_orders -- Window function
FROM order_delivered
LEFT JOIN order_scores ON order_delivered.order_id = order_scores.order_id
GROUP BY delivery_flag
ORDER BY delivery_flag;