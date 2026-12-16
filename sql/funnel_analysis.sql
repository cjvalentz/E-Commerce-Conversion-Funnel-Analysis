-- ==========================================
-- QUERY 1: Independent Event/User Counts
-- ==========================================


SELECT

  COUNT(DISTINCT IF(event_name = 'session_start', user_pseudo_id, NULL)) AS sessions_started_users,

  COUNT(DISTINCT IF(event_name = 'view_item', user_pseudo_id, NULL)) AS product_view_users,

  COUNT(DISTINCT IF (event_name = 'add_to_cart', user_pseudo_id, NULL)) AS cart_users,

  COUNT(DISTINCT IF (event_name = 'begin_checkout', user_pseudo_id, NULL)) AS checkout_users,

  COUNT(DISTINCT IF (event_name = 'purchase', user_pseudo_id, NULL)) AS purchasing_users

FROM
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`;

-- ==========================================
-- QUERY 2: Sequential Session Funnel Analysis
-- ==========================================

-- Step 1: Extract relevant events and session identifiers

WITH raw_events AS (
  SELECT
    user_pseudo_id,

    (SELECT value.int_value
    FROM UNNEST(event_params)
    WHERE key = 'ga_session_id') AS ga_session_id, event_name, event_timestamp

    FROM
      `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`

    WHERE
      _TABLE_SUFFIX BETWEEN '20201101' AND '2021031'
      AND event_name IN (
        'session_start',
        'view_item',
        'add_to_cart',
        'begin_checkout',
        'purchase'
      )
      AND user_pseudo_id IS NOT NULL
),

-- Step 2: Group events into individual sessions

sessions AS (
  SELECT
    user_pseudo_id,
    ga_session_id,

    ARRAY_AGG(
      STRUCT(event_name, event_timestamp)
      ORDER BY event_timestamp
    ) AS events

  FROM raw_events
  WHERE ga_session_id IS NOT NULL

  GROUP BY
    user_pseudo_id,
    ga_session_id
),

-- Step 3: Identify session start

step_1 AS (
  SELECT *,
  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'session_start'
  ) AS session_start_ts

  FROM sessions  
),

-- Step 4: Identify product views after session start

step_2 AS (
  SELECT *,
  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'view_item'
      AND e.event_timestamp > session_start_ts
  ) AS product_view_ts

  FROM step_1
),

-- Step 5: Identify cart additions after product views

step_3 AS (
  SELECT *,
  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'add_to_cart'
      AND e.event_timestamp > product_view_ts
  ) AS cart_ts

  FROM step_2
),

-- Step 6: Identify checkout after cart additions

step_4 AS (
  SELECT *,
  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'begin_checkout'
      AND e.event_timestamp > cart_ts
  ) AS checkout_ts

  FROM step_3  
),

-- Step 7: Identify purchases after checkout

step_5 AS (
  SELECT *,
  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'purchase'
      AND e.event_timestamp > checkout_ts
  ) AS purchase_ts

  FROM step_4
)

-- Step 8: Calculate sequential funnel totals

SELECT
  
  COUNTIF(session_start_ts IS NOT NULL)
    AS sessions_started,

  COUNTIF(product_view_ts IS NOT NULL)
    AS product_view_sessions,

  COUNTIF(cart_ts IS NOT NULL)
    AS cart_sessions,

  COUNTIF(checkout_ts IS NOT NULL)
    AS checkout_sessions,

    COUNTIF(purchase_ts IS NOT NULL)
    AS purchase_sessions,

FROM step_5;

