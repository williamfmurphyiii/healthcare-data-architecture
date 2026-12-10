-- =====================================================================
-- Healthcare Insights Engine | Star Schema & OLAP section
-- 07_olap_cubes.sql
-- Run AFTER 06_olap_star_schema.sql. Use Run Script (F5) with nothing
-- selected in the editor (if text is selected, only that text runs).
--
-- Builds the dimensional cubes on top of the star schema, two ways:
--   PART A  Oracle Analytic View (DW_ENCOUNTER_AV): Oracle's native OLAP cube.
--           Attribute dimensions + hierarchies + measures, including
--           calculated measures (average cost, cost per minute, prior
--           period, % change, share of parent).
--   PART B  Relational cube view (DW_ENCOUNTER_CUBE_V): GROUP BY ROLLUP + CUBE
--           pre-computes every subtotal combination. Works in any Oracle
--           version, so it is also the backup if Part A is not allowed.
--   PART C  Materialized cube (DW_MV_MONTHLY_DX): the same idea stored on
--           disk for fast dashboards. Optional.
-- =====================================================================

-- Optional clean start
-- DROP ANALYTIC VIEW dw_encounter_av;
-- DROP HIERARCHY dw_calendar_hier;   DROP HIERARCHY dw_season_hier;
-- DROP HIERARCHY dw_patient_age_hier; DROP HIERARCHY dw_patient_smoking_hier;
-- DROP HIERARCHY dw_provider_hier;   DROP HIERARCHY dw_diagnosis_hier;
-- DROP HIERARCHY dw_condition_hier;  DROP HIERARCHY dw_enc_type_hier;
-- DROP ATTRIBUTE DIMENSION dw_time_ad;     DROP ATTRIBUTE DIMENSION dw_patient_ad;
-- DROP ATTRIBUTE DIMENSION dw_provider_ad; DROP ATTRIBUTE DIMENSION dw_diagnosis_ad;
-- DROP ATTRIBUTE DIMENSION dw_enc_type_ad;
-- DROP VIEW dw_encounter_cube_v;
-- DROP MATERIALIZED VIEW dw_mv_monthly_dx;

-- =====================================================================
-- PART A. Analytic View cube
-- =====================================================================

-- A1. Attribute dimensions: which columns form each level, and how they roll up.
CREATE OR REPLACE ATTRIBUTE DIMENSION dw_time_ad
USING dw_dim_time
ATTRIBUTES (time_key, full_date, day_label, month_key, month_label, month_num, month_short,
            quarter_key, quarter_label, calendar_year, year_label, season, season_order)
LEVEL day_lvl
  KEY time_key
  MEMBER NAME day_label
  ORDER BY full_date
  DETERMINES (full_date, month_key, month_num)
LEVEL month_lvl
  KEY month_key
  MEMBER NAME month_label
  ORDER BY month_key
  DETERMINES (quarter_key)
LEVEL quarter_lvl
  KEY quarter_key
  MEMBER NAME quarter_label
  ORDER BY quarter_key
  DETERMINES (calendar_year)
LEVEL year_lvl
  KEY calendar_year
  MEMBER NAME year_label
  ORDER BY calendar_year
LEVEL month_of_year_lvl
  KEY month_num
  MEMBER NAME month_short
  ORDER BY month_num
  DETERMINES (season)
LEVEL season_lvl
  KEY season
  MEMBER NAME season
  ORDER BY season_order
  DETERMINES (season_order)
ALL MEMBER NAME 'All Time';

CREATE OR REPLACE ATTRIBUTE DIMENSION dw_patient_ad
USING dw_dim_patient
ATTRIBUTES (patient_key, patient_label, age_group, age_group_order, smoking_status)
LEVEL patient_lvl
  KEY patient_key
  MEMBER NAME patient_label
  ORDER BY patient_key
  DETERMINES (age_group, smoking_status)
LEVEL age_group_lvl
  KEY age_group
  MEMBER NAME age_group
  ORDER BY age_group_order
  DETERMINES (age_group_order)
LEVEL smoking_lvl
  KEY smoking_status
  MEMBER NAME smoking_status
  ORDER BY smoking_status
ALL MEMBER NAME 'All Patients';

CREATE OR REPLACE ATTRIBUTE DIMENSION dw_provider_ad
USING dw_dim_provider
ATTRIBUTES (provider_key, provider_name, specialty, service_line)
LEVEL provider_lvl
  KEY provider_key
  MEMBER NAME provider_name
  ORDER BY provider_key
  DETERMINES (specialty)
LEVEL specialty_lvl
  KEY specialty
  MEMBER NAME specialty
  ORDER BY specialty
  DETERMINES (service_line)
LEVEL service_line_lvl
  KEY service_line
  MEMBER NAME service_line
  ORDER BY service_line
ALL MEMBER NAME 'All Providers';

CREATE OR REPLACE ATTRIBUTE DIMENSION dw_diagnosis_ad
USING dw_dim_diagnosis
ATTRIBUTES (diagnosis_key, diagnosis_code, diagnosis_name, category, condition_type)
LEVEL diagnosis_lvl
  KEY diagnosis_key
  MEMBER NAME diagnosis_name
  ORDER BY diagnosis_code
  DETERMINES (diagnosis_code, category, condition_type)
LEVEL category_lvl
  KEY category
  MEMBER NAME category
  ORDER BY category
LEVEL condition_lvl
  KEY condition_type
  MEMBER NAME condition_type
  ORDER BY condition_type
ALL MEMBER NAME 'All Diagnoses';

CREATE OR REPLACE ATTRIBUTE DIMENSION dw_enc_type_ad
USING dw_dim_encounter_type
ATTRIBUTES (enc_type_key, encounter_type, care_setting, acuity_rank)
LEVEL enc_type_lvl
  KEY enc_type_key
  MEMBER NAME encounter_type
  ORDER BY acuity_rank
  DETERMINES (acuity_rank, care_setting)
LEVEL care_setting_lvl
  KEY care_setting
  MEMBER NAME care_setting
  ORDER BY care_setting
ALL MEMBER NAME 'All Encounter Types';

-- A2. Hierarchies (drill paths). Each line reads bottom -> top.
CREATE OR REPLACE HIERARCHY dw_calendar_hier USING dw_time_ad
  (day_lvl CHILD OF month_lvl CHILD OF quarter_lvl CHILD OF year_lvl);

CREATE OR REPLACE HIERARCHY dw_season_hier USING dw_time_ad
  (day_lvl CHILD OF month_of_year_lvl CHILD OF season_lvl);

CREATE OR REPLACE HIERARCHY dw_patient_age_hier USING dw_patient_ad
  (patient_lvl CHILD OF age_group_lvl);

CREATE OR REPLACE HIERARCHY dw_patient_smoking_hier USING dw_patient_ad
  (patient_lvl CHILD OF smoking_lvl);

CREATE OR REPLACE HIERARCHY dw_provider_hier USING dw_provider_ad
  (provider_lvl CHILD OF specialty_lvl CHILD OF service_line_lvl);

CREATE OR REPLACE HIERARCHY dw_diagnosis_hier USING dw_diagnosis_ad
  (diagnosis_lvl CHILD OF category_lvl);

CREATE OR REPLACE HIERARCHY dw_condition_hier USING dw_diagnosis_ad
  (diagnosis_lvl CHILD OF condition_lvl);

CREATE OR REPLACE HIERARCHY dw_enc_type_hier USING dw_enc_type_ad
  (enc_type_lvl CHILD OF care_setting_lvl);

-- A3. The cube: fact table + dimensions + measures
CREATE OR REPLACE ANALYTIC VIEW dw_encounter_av
USING dw_fact_encounters
DIMENSION BY (
  dw_time_ad      KEY time_key      REFERENCES time_key
                  HIERARCHIES (dw_calendar_hier DEFAULT, dw_season_hier),
  dw_patient_ad   KEY patient_key   REFERENCES patient_key
                  HIERARCHIES (dw_patient_age_hier DEFAULT, dw_patient_smoking_hier),
  dw_provider_ad  KEY provider_key  REFERENCES provider_key
                  HIERARCHIES (dw_provider_hier DEFAULT),
  dw_diagnosis_ad KEY diagnosis_key REFERENCES diagnosis_key
                  HIERARCHIES (dw_diagnosis_hier DEFAULT, dw_condition_hier),
  dw_enc_type_ad  KEY enc_type_key  REFERENCES enc_type_key
                  HIERARCHIES (dw_enc_type_hier DEFAULT)
)
MEASURES (
  -- stored (base) measures
  encounters        FACT encounter_count  AGGREGATE BY SUM,
  total_cost        FACT total_cost       AGGREGATE BY SUM,
  total_minutes     FACT duration_minutes AGGREGATE BY SUM,
  treatment_lines   FACT treatment_count  AGGREGATE BY SUM,
  max_cost          FACT total_cost       AGGREGATE BY MAX,
  -- calculated measures (computed at every level of every hierarchy)
  avg_cost          AS (ROUND(total_cost / encounters, 2)),
  avg_minutes       AS (ROUND(total_minutes / encounters, 1)),
  cost_per_minute   AS (ROUND(total_cost / total_minutes, 2)),
  cost_prior_period AS (LAG(total_cost) OVER (HIERARCHY dw_calendar_hier OFFSET 1)),
  cost_change_pct   AS (ROUND(LAG_DIFF_PERCENT(total_cost) OVER (HIERARCHY dw_calendar_hier OFFSET 1) * 100, 1)),
  cost_share_of_category_pct AS (ROUND(SHARE_OF(total_cost HIERARCHY dw_diagnosis_hier PARENT) * 100, 1)),
  -- % of the encounters in the same slice (e.g. same season) that fall in this diagnosis group
  encounter_mix_pct AS (ROUND(SHARE_OF(encounters HIERARCHY dw_diagnosis_hier PARENT) * 100, 1))
)
DEFAULT MEASURE total_cost;

-- A4. Quick test: one row per year (all diagnoses, all providers, ...)
SELECT dw_calendar_hier.member_name AS year,
       encounters, total_cost, avg_cost, avg_minutes, cost_per_minute,
       cost_prior_period, cost_change_pct
FROM   dw_encounter_av HIERARCHIES (dw_calendar_hier)
WHERE  dw_calendar_hier.level_name = 'YEAR_LVL'
ORDER  BY dw_calendar_hier.hier_order;

-- =====================================================================
-- PART B. Relational cube view (GROUP BY ROLLUP + CUBE)
--   ROLLUP(year, quarter, month) follows the time hierarchy (no quarter
--   without its year), CUBE(category, specialty, encounter_type) gives every
--   combination of the other three dimensions.
--   4 time levels x 8 cube combinations = 32 grouping sets (2,051 cells
--   with the seed data: 87 All Time + 255 Year + 549 Quarter + 1,160 Month).
--   The G_ columns are 1 when that dimension is rolled up to "All".
-- =====================================================================
CREATE OR REPLACE VIEW dw_encounter_cube_v AS
SELECT t.calendar_year,
       t.quarter_label,
       t.month_key,
       t.month_label,
       d.category        AS diagnosis_category,
       pr.specialty,
       et.encounter_type,
       GROUPING(t.calendar_year)  AS g_year,
       GROUPING(t.quarter_label)  AS g_quarter,
       GROUPING(t.month_label)    AS g_month,
       GROUPING(d.category)       AS g_category,
       GROUPING(pr.specialty)     AS g_specialty,
       GROUPING(et.encounter_type) AS g_type,
       GROUPING_ID(t.calendar_year, t.quarter_label, t.month_label,
                   d.category, pr.specialty, et.encounter_type) AS grouping_id,
       CASE WHEN GROUPING(t.calendar_year) = 1 THEN 'All Time'
            WHEN GROUPING(t.quarter_label) = 1 THEN 'Year'
            WHEN GROUPING(t.month_label)   = 1 THEN 'Quarter'
            ELSE 'Month' END                AS time_level,
       SUM(f.encounter_count)                                 AS encounters,
       SUM(f.total_cost)                                      AS total_cost,
       ROUND(AVG(f.total_cost), 2)                            AS avg_cost,
       SUM(f.duration_minutes)                                AS total_minutes,
       ROUND(AVG(f.duration_minutes), 1)                      AS avg_minutes,
       ROUND(SUM(f.total_cost) / SUM(f.duration_minutes), 2)  AS cost_per_minute
FROM   dw_fact_encounters f
JOIN   dw_dim_time           t  ON t.time_key      = f.time_key
JOIN   dw_dim_diagnosis      d  ON d.diagnosis_key = f.diagnosis_key
JOIN   dw_dim_provider       pr ON pr.provider_key = f.provider_key
JOIN   dw_dim_encounter_type et ON et.enc_type_key = f.enc_type_key
GROUP  BY ROLLUP (t.calendar_year, t.quarter_label, (t.month_key, t.month_label)),
          CUBE   (d.category, pr.specialty, et.encounter_type);

-- B1. How many cells the cube holds per time level
SELECT time_level, COUNT(*) AS cube_cells
FROM   dw_encounter_cube_v
GROUP  BY time_level
ORDER  BY MIN(g_year + g_quarter + g_month) DESC;

-- B2. Grand total cell (everything rolled up): must equal the reconciliation in 06
SELECT encounters, total_cost, avg_cost, avg_minutes, cost_per_minute
FROM   dw_encounter_cube_v
WHERE  grouping_id = 63;

-- =====================================================================
-- PART C. Materialized cube (optional): monthly cost by diagnosis with
-- subtotals, stored for dashboards. Skip if your account cannot create
-- materialized views. Refresh after a warehouse load with:
--   EXEC DBMS_MVIEW.REFRESH('DW_MV_MONTHLY_DX', 'C');
-- =====================================================================
CREATE MATERIALIZED VIEW dw_mv_monthly_dx
BUILD IMMEDIATE
REFRESH COMPLETE ON DEMAND
AS
SELECT t.calendar_year, t.month_key, t.month_label,
       d.category, d.diagnosis_name,
       GROUPING_ID(t.calendar_year, t.month_key, t.month_label, d.category, d.diagnosis_name) AS grouping_id,
       SUM(f.encounter_count) AS encounters,
       SUM(f.total_cost)      AS total_cost,
       SUM(f.duration_minutes) AS total_minutes
FROM   dw_fact_encounters f
JOIN   dw_dim_time      t ON t.time_key      = f.time_key
JOIN   dw_dim_diagnosis d ON d.diagnosis_key = f.diagnosis_key
GROUP  BY ROLLUP ((t.calendar_year), (t.month_key, t.month_label)),
          ROLLUP ((d.category), (d.diagnosis_name));

SELECT COUNT(*) AS mv_rows FROM dw_mv_monthly_dx;
