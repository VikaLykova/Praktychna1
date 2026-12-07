
-- За трьома погодинними вимірюваннями оцінюємо темп заповнення.
-- Припускаємо, що цей темп зберігається і контейнер не спорожнюють.

WITH samples AS (
    SELECT
        b.bin_id,
        f.measured_at,
        100 * (1 - f.distance_cm::numeric / NULLIF(b.height_cm, 0)) AS fill_pct,
        EXTRACT(EPOCH FROM (
            f.measured_at - TIMESTAMPTZ '2025-11-12 14:00:00+02'
        )) / 3600.0 AS hour_offset
    FROM airq.bin AS b
    LEFT JOIN airq.fill_reading AS f
        ON f.bin_id = b.bin_id
       AND f.measured_at IN (
           TIMESTAMPTZ '2025-11-12 12:00:00+02',
           TIMESTAMPTZ '2025-11-12 13:00:00+02',
           TIMESTAMPTZ '2025-11-12 14:00:00+02'
       )
    WHERE b.is_active
),
forecast AS (
    SELECT
        bin_id,
        MAX(fill_pct) FILTER (WHERE hour_offset = 0) AS current_fill,
        COUNT(DISTINCT measured_at) FILTER (
            WHERE fill_pct IS NOT NULL
        ) AS hours_observed,
        REGR_SLOPE(
            fill_pct::double precision,
            hour_offset::double precision
        ) AS rate_per_hour
    FROM samples
    GROUP BY bin_id
),
decisions AS (
    SELECT
        CASE
            WHEN current_fill >= 100 THEN 'pickup'
            WHEN hours_observed < 3 OR rate_per_hour IS NULL THEN 'unknown'
            WHEN current_fill + 24 * rate_per_hour >= 100 THEN 'pickup'
            ELSE 'skip'
        END AS decision
    FROM forecast
)
SELECT
    COUNT(*) AS total_bins,
    COUNT(*) FILTER (WHERE decision = 'pickup') AS need_pickup_24h,
    COUNT(*) FILTER (WHERE decision = 'skip') AS can_skip_24h,
    COUNT(*) FILTER (WHERE decision = 'unknown') AS insufficient_data
FROM decisions;