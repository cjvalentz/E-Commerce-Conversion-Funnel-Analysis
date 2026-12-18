-- ==========================================
-- E-COMMERCE CONVERSION ANALYSIS
-- ==========================================

-- STEP 1: Extract relevant events

WITH raw_events AS (
  SELECT user_pseudo_id,
  (SELECT value.int_value
  FROM UNNEST(event_params)
  WHERE key = 'ga_session_id') AS ga_session_id,
  event_name,
  event_timestamp

  FROM
    
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    
  WHERE
    _TABLE_SUFFIX BETWEEN '20201101' AND '20210131' 
    AND event_name IN (
      'session_start',
      'view_item',
      'add_to_cart',
      'begin_checkout',
      'purchase'
    )
    AND user_pseudo_id IS NOT NULL
  ),

-- STEP 2: Group events by session

sessions AS (
  SELECT user_pseudo_id,
  ga_session_id,

  ARRAY_AGG(
    STRUCT(event_name, event_timestamp)
    ORDER BY event_timestamp
  ) AS events

  FROM raw_events
  WHERE ga_session_id IS NOT NULL

  GROUP BY
    user_pseudo_id, ga_session_id

),


-- STEP 3: Identify sequential funnel stages

funnel_stages AS (
  SELECT user_pseudo_id, ga_session_id,

  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'session_start'
  ) AS session_start_ts,

  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'view_item'
  ) AS product_view_ts,

  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'add_to_cart'
  ) AS cart_ts,

  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'begin_checkout'
  ) AS checkout_ts,

  (
    SELECT MIN(e.event_timestamp)
    FROM UNNEST(events) AS e
    WHERE e.event_name = 'purchase'
  ) AS purchase_ts,

    events

    FROM sessions

),

-- STEP 4: Enforce sequential event progression

sequential_funnel AS (
  SELECT 
    COUNTIF(session_start_ts IS NOT NULL)
      AS sessions_started,

    COUNTIF(
      product_view_ts > session_start_ts
    ) AS product_view_sessions,

    COUNTIF(
      cart_ts > product_view_ts
    ) AS cart_sessions,

    COUNTIF(
      checkout_ts > cart_ts
    ) AS checkout_sessions,

    COUNTIF(
      purchase_ts > checkout_ts
    ) AS purchase_sessions

    FROM funnel_stages
),

-- STEP 5: Organize funnel results into rows

funnel_counts AS (

  SELECT 1 AS stage_order,
    'Session Started' AS funnel_stage,
    sessions_started AS sessions
  FROM sequential_funnel

  UNION ALL

  SELECT 2, 'Product Viewed', product_view_sessions
  FROM sequential_funnel

  UNION ALL

  SELECT 3, 'Added to Cart', cart_sessions
  FROM sequential_funnel

  UNION ALL

  SELECT 4, 'Checkout Started', checkout_sessions
  FROM sequential_funnel

  UNION ALL

  SELECT 5, 'Purchase Completed', purchase_sessions
  FROM sequential_funnel

),

-- STEP 6: Calculate conversion and drop-off metrics

conversion_metrics AS (
  SELECT
    stage_order,
    funnel_stage,
    sessions,

    LAG(sessions) OVER (
      ORDER BY stage_order
    ) AS previous_stage_sessions,

    MAX(
      IF(stage_order = 1, sessions, NULL)
    ) OVER () AS starting_sessions

  FROM funnel_counts

)

-- STEP 7: Final analytical output

SELECT funnel_stage, sessions, previous_stage_sessions,
  ROUND(
    SAFE_DIVIDE(sessions, previous_stage_sessions) * 100,
    2
  ) AS conversion_rate_pct,

  previous_stage_sessions - sessions AS dropped_sessions,

  ROUND(
    (1 - SAFE_DIVIDE(sessions, previous_stage_sessions))*100,
    2
  ) AS drop_off_rate_pct,

  ROUND(
    SAFE_DIVIDE(sessions, starting_sessions) * 100,
    2
  ) AS overall_conversion_pct

FROM conversion_metrics

ORDER BY stage_order;
















