-- Views and reporting queries (window functions, percentiles, aggregates)

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- View: Regions with many listings and sales
CREATE OR REPLACE VIEW high_demand_areas AS
WITH base AS (
  SELECT
    p.region,
    COUNT(*) AS total_listings,
    COUNT(*) FILTER (WHERE p.status IN ('listed','under_contract')) AS active_listings,
    COUNT(t.id) FILTER (WHERE t.status = 'closed') AS total_closed_sales
  FROM properties p
  LEFT JOIN transactions t
    ON t.property_id = p.id AND t.status = 'closed'
  GROUP BY p.region
)
SELECT
  region,
  total_listings,
  active_listings,
  total_closed_sales,
  (total_listings + total_closed_sales) AS total_activity
FROM base
ORDER BY total_activity DESC, region;

-- View: Monthly price trends by region with MoM percent change
CREATE OR REPLACE VIEW price_trends_monthly AS
WITH sale_agg AS (
  SELECT
    p.region,
    DATE_TRUNC('month', t.sale_date)::date AS month,
    ROUND(AVG(t.sale_price)::numeric, 2) AS avg_sale_price,
    COUNT(*) AS sales_count
  FROM transactions t
  JOIN properties p ON p.id = t.property_id
  WHERE t.status = 'closed'
  GROUP BY p.region, DATE_TRUNC('month', t.sale_date)
),
list_agg AS (
  SELECT
    p.region,
    DATE_TRUNC('month', p.list_date)::date AS month,
    ROUND(AVG(p.listing_price)::numeric, 2) AS avg_listing_price,
    COUNT(*) AS listings_count
  FROM properties p
  GROUP BY p.region, DATE_TRUNC('month', p.list_date)
),
merged AS (
  SELECT
    COALESCE(sa.region, la.region) AS region,
    COALESCE(sa.month, la.month) AS month,
    sa.avg_sale_price,
    sa.sales_count,
    la.avg_listing_price,
    la.listings_count
  FROM sale_agg sa
  FULL OUTER JOIN list_agg la
    ON sa.region = la.region AND sa.month = la.month
)
SELECT
  region,
  month,
  avg_sale_price,
  sales_count,
  avg_listing_price,
  listings_count,
  ROUND(
    CASE
      WHEN LAG(avg_sale_price) OVER (PARTITION BY region ORDER BY month) IS NULL
           OR LAG(avg_sale_price) OVER (PARTITION BY region ORDER BY month) = 0
      THEN NULL
      ELSE ((avg_sale_price - LAG(avg_sale_price) OVER (PARTITION BY region ORDER BY month))
             / LAG(avg_sale_price) OVER (PARTITION BY region ORDER BY month)) * 100
    END
  , 2) AS sale_price_mom_pct,
  ROUND(
    CASE
      WHEN LAG(avg_listing_price) OVER (PARTITION BY region ORDER BY month) IS NULL
           OR LAG(avg_listing_price) OVER (PARTITION BY region ORDER BY month) = 0
      THEN NULL
      ELSE ((avg_listing_price - LAG(avg_listing_price) OVER (PARTITION BY region ORDER BY month))
             / LAG(avg_listing_price) OVER (PARTITION BY region ORDER BY month)) * 100
    END
  , 2) AS listing_price_mom_pct
FROM merged
ORDER BY region, month;

-- Reports

-- 1) Average listing price by region
--    and average sale price by region (closed transactions)
-- Average listing price by region
SELECT
  region,
  ROUND(AVG(listing_price)::numeric, 2) AS avg_listing_price
FROM properties
GROUP BY region
ORDER BY region;

-- Average sale price by region (closed only)
SELECT
  p.region,
  ROUND(AVG(t.sale_price)::numeric, 2) AS avg_sale_price
FROM transactions t
JOIN properties p ON p.id = t.property_id
WHERE t.status = 'closed'
GROUP BY p.region
ORDER BY p.region;

-- 2) Median prices by city + property_type
-- Median listing price
SELECT
  city,
  property_type,
  PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY listing_price)::numeric(12,2) AS median_listing_price
FROM properties
GROUP BY city, property_type
ORDER BY city, property_type;

-- Median sale price (closed) by city + property_type
SELECT
  p.city,
  p.property_type,
  PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY t.sale_price)::numeric(12,2) AS median_sale_price
FROM transactions t
JOIN properties p ON p.id = t.property_id
WHERE t.status = 'closed'
GROUP BY p.city, p.property_type
ORDER BY p.city, p.property_type;

-- 3) Price distribution using percentiles for sale prices by region
-- Returns an array of percentiles [p10, p25, p50, p75, p90]
SELECT
  p.region,
  PERCENTILE_CONT(ARRAY[0.10, 0.25, 0.50, 0.75, 0.90]) WITHIN GROUP (ORDER BY t.sale_price)
    ::numeric[] AS sale_price_percentiles
FROM transactions t
JOIN properties p ON p.id = t.property_id
WHERE t.status = 'closed'
GROUP BY p.region
ORDER BY p.region;
