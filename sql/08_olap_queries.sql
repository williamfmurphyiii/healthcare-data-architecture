-- =====================================================================
-- Healthcare Insights Engine | Star Schema & OLAP section
-- 08_olap_queries.sql
-- Run AFTER 06 and 07. Read-only: nothing here changes data.
-- Run each query on its own (cursor in the statement + Run / Ctrl+Enter)
-- to get a clean result grid for screenshots, or Run Script (F5) for all.
-- Tested in Oracle FreeSQL (26ai): all 15 queries run without errors.
--
--   Q1  Cost per diagnosis over time (ROLLUP)           <- required example
--   Q2  Cost per diagnosis over time (Analytic View, YoY change)
--   Q3  Seasonal diagnosis patterns (season x category, PIVOT)
--   Q4  Seasonal mix from the cube (Analytic View, season hierarchy)
--   Q5  Treatment trends by year (ROLLUP + LAG)
--   Q6  Cost efficiency by specialty and encounter type (CUBE)
--   Q7  Provider cost efficiency index vs. specialty average
--   Q8  OLAP operations on the cube view: slice, dice, drill-down, roll-up
--   Q9  Drill-down through the calendar hierarchy (Analytic View)
--   Q10 Lifestyle (JSON-sourced) x condition type: input for risk flags
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q1. Cost per diagnosis over time
--     Year > diagnosis category > diagnosis, with subtotals at each level.
-- ---------------------------------------------------------------------
SELECT CASE WHEN GROUPING(t.calendar_year) = 1 THEN 'ALL YEARS'
            ELSE t.year_label END                                   AS year,
       CASE WHEN GROUPING(d.category) = 1 THEN '(year total)'
            ELSE d.category END                                     AS category,
       CASE WHEN GROUPING(d.diagnosis_name) = 1 AND GROUPING(d.category) = 0
            THEN '(category total)' ELSE d.diagnosis_name END       AS diagnosis,
       SUM(f.encounter_count)          AS encounters,
       SUM(f.total_cost)               AS total_cost,
       ROUND(AVG(f.total_cost), 2)     AS avg_cost_per_visit
FROM   dw_fact_encounters f
JOIN   dw_dim_time      t ON t.time_key      = f.time_key
JOIN   dw_dim_diagnosis d ON d.diagnosis_key = f.diagnosis_key
GROUP  BY ROLLUP ((t.calendar_year, t.year_label), d.category, d.diagnosis_name)
ORDER  BY t.calendar_year NULLS LAST, d.category NULLS FIRST, d.diagnosis_name NULLS FIRST;

-- ---------------------------------------------------------------------
-- Q2. Cost per diagnosis category over time from the Analytic View.
--     cost_change_pct = change vs. the same category in the prior year.
--     cost_share_of_category_pct = category share of that year's total cost.
-- ---------------------------------------------------------------------
SELECT dw_calendar_hier.member_name    AS year,
       dw_diagnosis_hier.member_name   AS category,
       encounters,
       total_cost,
       avg_cost,
       cost_prior_period               AS prior_year_cost,
       cost_change_pct                 AS yoy_change_pct,
       cost_share_of_category_pct      AS share_of_year_cost_pct
FROM   dw_encounter_av HIERARCHIES (dw_calendar_hier, dw_diagnosis_hier)
WHERE  dw_calendar_hier.level_name  = 'YEAR_LVL'
AND    dw_diagnosis_hier.level_name = 'CATEGORY_LVL'
ORDER  BY dw_diagnosis_hier.hier_order, dw_calendar_hier.hier_order;

-- ---------------------------------------------------------------------
-- Q3. Seasonal diagnosis patterns: encounters per season and category.
--     The winter respiratory peak is visible in the Respiratory row.
-- ---------------------------------------------------------------------
SELECT *
FROM (
  SELECT d.category, t.season, f.encounter_count
  FROM   dw_fact_encounters f
  JOIN   dw_dim_time      t ON t.time_key      = f.time_key
  JOIN   dw_dim_diagnosis d ON d.diagnosis_key = f.diagnosis_key
)
PIVOT (SUM(encounter_count) FOR season IN ('Winter' AS winter, 'Spring' AS spring,
                                            'Summer' AS summer, 'Fall' AS fall))
ORDER BY category;

-- Q3b. Respiratory cases by month of year (all years combined)
SELECT t.month_num, t.month_short, t.season,
       SUM(CASE WHEN d.category = 'Respiratory' THEN 1 ELSE 0 END) AS respiratory_cases,
       COUNT(*)                                                    AS all_cases,
       ROUND(100 * SUM(CASE WHEN d.category = 'Respiratory' THEN 1 ELSE 0 END) / COUNT(*), 1)
                                                                   AS respiratory_pct
FROM   dw_fact_encounters f
JOIN   dw_dim_time      t ON t.time_key      = f.time_key
JOIN   dw_dim_diagnosis d ON d.diagnosis_key = f.diagnosis_key
GROUP  BY t.month_num, t.month_short, t.season
ORDER  BY t.month_num;

-- ---------------------------------------------------------------------
-- Q4. Seasonal mix from the cube: share of each season's encounters
--     that fall in each diagnosis category (season hierarchy).
-- ---------------------------------------------------------------------
SELECT dw_season_hier.member_name     AS season,
       dw_diagnosis_hier.member_name  AS category,
       encounters,
       encounter_mix_pct              AS pct_of_season_encounters,
       avg_cost
FROM   dw_encounter_av HIERARCHIES (dw_season_hier, dw_diagnosis_hier)
WHERE  dw_season_hier.level_name    = 'SEASON_LVL'
AND    dw_diagnosis_hier.level_name = 'CATEGORY_LVL'
ORDER  BY dw_season_hier.hier_order, encounters DESC;

-- ---------------------------------------------------------------------
-- Q5. Treatment trends: treatments per year by category and treatment,
--     with year-over-year change.
-- ---------------------------------------------------------------------
WITH yearly AS (
  SELECT t.calendar_year, tr.treatment_category, tr.treatment_name,
         SUM(ft.treatment_count) AS treatments
  FROM   dw_fact_treatments ft
  JOIN   dw_dim_time      t  ON t.time_key       = ft.time_key
  JOIN   dw_dim_treatment tr ON tr.treatment_key = ft.treatment_key
  GROUP  BY t.calendar_year, tr.treatment_category, tr.treatment_name
)
SELECT calendar_year, treatment_category, treatment_name, treatments,
       LAG(treatments) OVER (PARTITION BY treatment_name ORDER BY calendar_year) AS prior_year,
       treatments - LAG(treatments) OVER (PARTITION BY treatment_name ORDER BY calendar_year) AS change
FROM   yearly
ORDER  BY treatment_category, treatment_name, calendar_year;

-- Q5b. Treatment volume rolled up: year x treatment category with subtotals
SELECT CASE WHEN GROUPING(t.calendar_year) = 1 THEN 'ALL' ELSE TO_CHAR(t.calendar_year) END AS year,
       CASE WHEN GROUPING(tr.treatment_category) = 1 THEN '(year total)'
            ELSE tr.treatment_category END                                AS treatment_category,
       SUM(ft.treatment_count)                                            AS treatments,
       COUNT(DISTINCT ft.patient_key)                                     AS patients_treated
FROM   dw_fact_treatments ft
JOIN   dw_dim_time      t  ON t.time_key       = ft.time_key
JOIN   dw_dim_treatment tr ON tr.treatment_key = ft.treatment_key
GROUP  BY ROLLUP (t.calendar_year, tr.treatment_category)
ORDER  BY t.calendar_year NULLS LAST, tr.treatment_category NULLS FIRST;

-- ---------------------------------------------------------------------
-- Q6. Cost efficiency: specialty x encounter type, every subtotal (CUBE).
--     cost_per_minute = total cost / total minutes (weighted, not AVG of ratios).
-- ---------------------------------------------------------------------
SELECT CASE WHEN GROUPING(pr.specialty) = 1 THEN 'ALL SPECIALTIES' ELSE pr.specialty END AS specialty,
       CASE WHEN GROUPING(et.encounter_type) = 1 THEN 'ALL TYPES' ELSE et.encounter_type END AS encounter_type,
       SUM(f.encounter_count)                                AS encounters,
       ROUND(AVG(f.total_cost), 2)                           AS avg_cost,
       ROUND(AVG(f.duration_minutes), 1)                     AS avg_minutes,
       ROUND(SUM(f.total_cost) / SUM(f.duration_minutes), 2) AS cost_per_minute
FROM   dw_fact_encounters f
JOIN   dw_dim_provider       pr ON pr.provider_key = f.provider_key
JOIN   dw_dim_encounter_type et ON et.enc_type_key = f.enc_type_key
GROUP  BY CUBE (pr.specialty, et.encounter_type)
ORDER  BY GROUPING(pr.specialty), pr.specialty, GROUPING(et.encounter_type), MIN(et.acuity_rank);

-- ---------------------------------------------------------------------
-- Q7. Provider cost efficiency index.
--     Compares each provider with the specialty average for the SAME mix
--     of encounter types, so a provider is not penalized for seeing more
--     inpatients. Index > 1.00 = more expensive than expected.
-- ---------------------------------------------------------------------
WITH by_type AS (
  SELECT pr.specialty, pr.provider_name, et.encounter_type,
         COUNT(*)                                   AS visits,
         SUM(f.total_cost)                          AS actual_cost
  FROM   dw_fact_encounters f
  JOIN   dw_dim_provider       pr ON pr.provider_key = f.provider_key
  JOIN   dw_dim_encounter_type et ON et.enc_type_key = f.enc_type_key
  GROUP  BY pr.specialty, pr.provider_name, et.encounter_type
), specialty_rate AS (
  SELECT pr.specialty, et.encounter_type, AVG(f.total_cost) AS expected_cost_per_visit
  FROM   dw_fact_encounters f
  JOIN   dw_dim_provider       pr ON pr.provider_key = f.provider_key
  JOIN   dw_dim_encounter_type et ON et.enc_type_key = f.enc_type_key
  GROUP  BY pr.specialty, et.encounter_type
)
SELECT b.specialty, b.provider_name,
       SUM(b.visits)                                                       AS visits,
       SUM(b.actual_cost)                                                  AS actual_cost,
       ROUND(SUM(b.visits * s.expected_cost_per_visit), 2)                 AS expected_cost,
       ROUND(SUM(b.actual_cost) / SUM(b.visits * s.expected_cost_per_visit), 2) AS efficiency_index,
       RANK() OVER (PARTITION BY b.specialty
                    ORDER BY SUM(b.actual_cost) / SUM(b.visits * s.expected_cost_per_visit)) AS rank_in_specialty
FROM   by_type b
JOIN   specialty_rate s ON s.specialty = b.specialty AND s.encounter_type = b.encounter_type
GROUP  BY b.specialty, b.provider_name
ORDER  BY b.specialty, efficiency_index;

-- ---------------------------------------------------------------------
-- Q8. Classic OLAP operations on the relational cube view
-- ---------------------------------------------------------------------
-- Q8a. SLICE: fix one dimension (year 2024), show cost by diagnosis category
SELECT diagnosis_category, encounters, total_cost, avg_cost
FROM   dw_encounter_cube_v
WHERE  calendar_year = 2024 AND g_year = 0 AND g_quarter = 1
AND    g_category = 0 AND g_specialty = 1 AND g_type = 1
ORDER  BY total_cost DESC;

-- Q8b. DICE: Respiratory + Emergency only, by year and specialty
SELECT calendar_year, specialty, encounters, total_cost, avg_cost, avg_minutes
FROM   dw_encounter_cube_v
WHERE  diagnosis_category = 'Respiratory' AND encounter_type = 'Emergency'
AND    g_year = 0 AND g_quarter = 1 AND g_specialty = 0
ORDER  BY calendar_year, specialty;

-- Q8c. DRILL-DOWN: 2025 by quarter, then by month (all other dimensions = All)
SELECT time_level, NVL(month_label, quarter_label) AS period, encounters, total_cost, avg_cost
FROM   dw_encounter_cube_v
WHERE  calendar_year = 2025 AND g_year = 0 AND g_quarter = 0
AND    g_category = 1 AND g_specialty = 1 AND g_type = 1
ORDER  BY quarter_label, g_month DESC, month_key;

-- Q8d. ROLL-UP: from encounter type up to all types, per year
SELECT calendar_year, NVL(encounter_type, 'ALL TYPES') AS encounter_type,
       encounters, total_cost, avg_cost, cost_per_minute
FROM   dw_encounter_cube_v
WHERE  g_year = 0 AND g_quarter = 1 AND g_category = 1 AND g_specialty = 1
ORDER  BY calendar_year, g_type, encounter_type;

-- ---------------------------------------------------------------------
-- Q9. Drill-down in the Analytic View: year -> quarter -> month for one
--     category. LEVEL_NAME and DEPTH come from the hierarchy itself.
--     Periods with no Respiratory visits (e.g. 2024-Q2, Q3) are not returned.
-- ---------------------------------------------------------------------
SELECT LPAD(' ', 2 * dw_calendar_hier.depth) || dw_calendar_hier.member_name AS period,
       dw_calendar_hier.level_name AS level_name,
       encounters, total_cost, avg_cost, cost_change_pct AS change_vs_prior_period_pct
FROM   dw_encounter_av HIERARCHIES (dw_calendar_hier, dw_diagnosis_hier)
WHERE  dw_diagnosis_hier.member_name = 'Respiratory'
AND    dw_diagnosis_hier.level_name  = 'CATEGORY_LVL'
AND    dw_calendar_hier.level_name IN ('YEAR_LVL', 'QUARTER_LVL', 'MONTH_LVL')
AND   (dw_calendar_hier.calendar_year = 2024                       -- year row
       OR dw_calendar_hier.quarter_key BETWEEN 20241 AND 20244        -- quarter rows
       OR dw_calendar_hier.month_key   BETWEEN 202401 AND 202412)     -- month rows
ORDER  BY dw_calendar_hier.hier_order;

-- ---------------------------------------------------------------------
-- Q10. Lifestyle x condition type. The lifestyle attributes in DW_DIM_PATIENT
--      were extracted from the JSON profiles during the ETL, so OLAP can slice
--      clinical cost by them. This feeds the at-risk patient use case.
-- ---------------------------------------------------------------------
SELECT p.smoking_status, p.bmi_category, d.condition_type,
       COUNT(DISTINCT p.patient_key)   AS patients,
       SUM(f.encounter_count)          AS encounters,
       SUM(f.total_cost)               AS total_cost,
       ROUND(AVG(f.total_cost), 2)     AS avg_cost
FROM   dw_fact_encounters f
JOIN   dw_dim_patient   p ON p.patient_key   = f.patient_key
JOIN   dw_dim_diagnosis d ON d.diagnosis_key = f.diagnosis_key
GROUP  BY ROLLUP (p.smoking_status, p.bmi_category, d.condition_type)
ORDER  BY p.smoking_status NULLS LAST, p.bmi_category NULLS FIRST, d.condition_type NULLS FIRST;
