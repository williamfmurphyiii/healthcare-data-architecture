-- =====================================================================
-- Healthcare Insights Engine | Relational Database (OLTP) section
-- 01_schema_oltp.sql  (drop-in replacement for 01_schema.sql)
-- Oracle FreeSQL / Oracle Database 23ai or later
--
-- Same 10 tables, same column names and column order as 01_schema.sql,
-- so 02_seed_data.sql, 03_analytics_and_duality.sql and the duality
-- view scripts work without any changes. What this version adds:
--   * named constraints (pk_, fk_, ck_, uq_) so errors are easy to read
--   * ON DELETE rules for child tables
--   * a rule that each encounter has at most ONE primary diagnosis
--   * a 5-digit ZIP code check and unique names for lookup tables
--   * indexes on every foreign key column and on visit_date
--   * table comments (data dictionary)
-- Run order: 01_schema_oltp.sql -> 02_seed_data.sql -> 03 -> 04 -> 05
-- =====================================================================

-- Optional clean start (only if the tables already exist). Run children first.
-- DROP TABLE hie_encounter_medications PURGE;
-- DROP TABLE hie_encounter_treatments  PURGE;
-- DROP TABLE hie_encounter_diagnoses   PURGE;
-- DROP TABLE hie_encounters            PURGE;
-- DROP TABLE hie_patient_profiles      PURGE;
-- DROP TABLE hie_medications           PURGE;
-- DROP TABLE hie_treatments            PURGE;
-- DROP TABLE hie_diagnoses             PURGE;
-- DROP TABLE hie_providers             PURGE;
-- DROP TABLE hie_patients              PURGE;

-- ---------------------------------------------------------------------
-- 1. Parent (independent) tables
-- ---------------------------------------------------------------------
CREATE TABLE hie_patients (
  patient_id   NUMBER(6)    CONSTRAINT pk_hie_patients PRIMARY KEY,
  full_name    VARCHAR2(80) NOT NULL,
  birth_date   DATE         NOT NULL,
  sex          CHAR(1)      CONSTRAINT ck_hie_patients_sex CHECK (sex IN ('F','M')),
  zip_code     CHAR(5)      NOT NULL
               CONSTRAINT ck_hie_patients_zip CHECK (REGEXP_LIKE(zip_code, '^[0-9]{5}$'))
);

CREATE TABLE hie_providers (
  provider_id    NUMBER(4)    CONSTRAINT pk_hie_providers PRIMARY KEY,
  provider_name  VARCHAR2(80) NOT NULL,
  specialty      VARCHAR2(40) NOT NULL
);

CREATE TABLE hie_diagnoses (
  diagnosis_id    NUMBER(4)    CONSTRAINT pk_hie_diagnoses PRIMARY KEY,
  diagnosis_code  VARCHAR2(12) NOT NULL CONSTRAINT uq_hie_diagnoses_code UNIQUE,
  diagnosis_name  VARCHAR2(80) NOT NULL,
  category        VARCHAR2(40) NOT NULL
);

CREATE TABLE hie_treatments (
  treatment_id    NUMBER(4)    CONSTRAINT pk_hie_treatments PRIMARY KEY,
  treatment_name  VARCHAR2(80) NOT NULL CONSTRAINT uq_hie_treatments_name UNIQUE,
  category        VARCHAR2(40) NOT NULL
);

CREATE TABLE hie_medications (
  medication_id    NUMBER(4)    CONSTRAINT pk_hie_medications PRIMARY KEY,
  medication_name  VARCHAR2(80) NOT NULL CONSTRAINT uq_hie_medications_name UNIQUE,
  drug_class       VARCHAR2(50) NOT NULL
);

-- ---------------------------------------------------------------------
-- 2. Transaction table: one row per patient visit
-- ---------------------------------------------------------------------
CREATE TABLE hie_encounters (
  encounter_id      NUMBER(6)    CONSTRAINT pk_hie_encounters PRIMARY KEY,
  patient_id        NUMBER(6)    NOT NULL
                    CONSTRAINT fk_hie_enc_patient REFERENCES hie_patients(patient_id),
  provider_id       NUMBER(4)    NOT NULL
                    CONSTRAINT fk_hie_enc_provider REFERENCES hie_providers(provider_id),
  visit_date        DATE         NOT NULL,
  duration_minutes  NUMBER(5)    NOT NULL
                    CONSTRAINT ck_hie_enc_duration CHECK (duration_minutes BETWEEN 5 AND 1440),
  encounter_type    VARCHAR2(20) NOT NULL
                    CONSTRAINT ck_hie_enc_type CHECK (encounter_type IN ('Outpatient','Emergency','Inpatient')),
  total_cost        NUMBER(10,2) NOT NULL
                    CONSTRAINT ck_hie_enc_cost CHECK (total_cost >= 0)
);

-- ---------------------------------------------------------------------
-- 3. Junction tables (resolve the many-to-many relationships)
--    Deleting an encounter also deletes its diagnosis/treatment/medication lines.
-- ---------------------------------------------------------------------
CREATE TABLE hie_encounter_diagnoses (
  encounter_id  NUMBER(6) NOT NULL
                CONSTRAINT fk_hie_ed_encounter REFERENCES hie_encounters(encounter_id) ON DELETE CASCADE,
  diagnosis_id  NUMBER(4) NOT NULL
                CONSTRAINT fk_hie_ed_diagnosis REFERENCES hie_diagnoses(diagnosis_id),
  is_primary    CHAR(1) DEFAULT 'N' NOT NULL
                CONSTRAINT ck_hie_ed_primary CHECK (is_primary IN ('Y','N')),
  CONSTRAINT hie_ed_pk PRIMARY KEY (encounter_id, diagnosis_id)
);

CREATE TABLE hie_encounter_treatments (
  encounter_id  NUMBER(6) NOT NULL
                CONSTRAINT fk_hie_et_encounter REFERENCES hie_encounters(encounter_id) ON DELETE CASCADE,
  treatment_id  NUMBER(4) NOT NULL
                CONSTRAINT fk_hie_et_treatment REFERENCES hie_treatments(treatment_id),
  CONSTRAINT hie_et_pk PRIMARY KEY (encounter_id, treatment_id)
);

CREATE TABLE hie_encounter_medications (
  encounter_id   NUMBER(6) NOT NULL
                 CONSTRAINT fk_hie_em_encounter REFERENCES hie_encounters(encounter_id) ON DELETE CASCADE,
  medication_id  NUMBER(4) NOT NULL
                 CONSTRAINT fk_hie_em_medication REFERENCES hie_medications(medication_id),
  CONSTRAINT hie_em_pk PRIMARY KEY (encounter_id, medication_id)
);

-- ---------------------------------------------------------------------
-- 4. One-to-one JSON profile (semi-structured data, used by the JSON/duality part)
-- ---------------------------------------------------------------------
CREATE TABLE hie_patient_profiles (
  patient_id    NUMBER(6) CONSTRAINT pk_hie_patient_profiles PRIMARY KEY
                CONSTRAINT fk_hie_profile_patient REFERENCES hie_patients(patient_id) ON DELETE CASCADE,
  profile_json  JSON NOT NULL
);

-- ---------------------------------------------------------------------
-- 5. Business rule: an encounter can have only ONE primary diagnosis.
--    Rows with is_primary = 'N' get NULL in the index, so they are not limited.
-- ---------------------------------------------------------------------
CREATE UNIQUE INDEX hie_ed_one_primary_ux
  ON hie_encounter_diagnoses (CASE WHEN is_primary = 'Y' THEN encounter_id END);

-- ---------------------------------------------------------------------
-- 6. Indexes on foreign keys and the most-searched column (faster joins,
--    and no full-table locks when a parent row is updated or deleted)
-- ---------------------------------------------------------------------
CREATE INDEX hie_enc_patient_ix  ON hie_encounters (patient_id);
CREATE INDEX hie_enc_provider_ix ON hie_encounters (provider_id);
CREATE INDEX hie_enc_date_ix     ON hie_encounters (visit_date);
CREATE INDEX hie_ed_diagnosis_ix ON hie_encounter_diagnoses (diagnosis_id);
CREATE INDEX hie_et_treatment_ix ON hie_encounter_treatments (treatment_id);
CREATE INDEX hie_em_medication_ix ON hie_encounter_medications (medication_id);

-- ---------------------------------------------------------------------
-- 7. Data dictionary comments
-- ---------------------------------------------------------------------
COMMENT ON TABLE hie_patients              IS 'One row per patient (synthetic data)';
COMMENT ON TABLE hie_providers             IS 'Doctors/clinicians who see patients';
COMMENT ON TABLE hie_diagnoses             IS 'Lookup of ICD-10 style diagnosis codes';
COMMENT ON TABLE hie_treatments            IS 'Lookup of procedures and services';
COMMENT ON TABLE hie_medications           IS 'Lookup of medications';
COMMENT ON TABLE hie_encounters            IS 'One row per visit: who, with whom, when, how long, how much';
COMMENT ON TABLE hie_encounter_diagnoses   IS 'Diagnoses recorded on each visit (M:N), one primary';
COMMENT ON TABLE hie_encounter_treatments  IS 'Treatments given on each visit (M:N)';
COMMENT ON TABLE hie_encounter_medications IS 'Medications prescribed on each visit (M:N)';
COMMENT ON TABLE hie_patient_profiles      IS 'Patient history and lifestyle as native JSON (1:1 with patient)';

-- ---------------------------------------------------------------------
-- 8. Quick check: 10 tables created
-- ---------------------------------------------------------------------
SELECT table_name FROM user_tables WHERE table_name LIKE 'HIE\_%' ESCAPE '\' ORDER BY table_name;



--=======================================================================
-- Seed Data
--=======================================================================
-- 944 total persistent rows. Execute after 01_schema.sql.
-- Deterministic, educational SYNTHETIC records. No real patient data.
BEGIN
  FOR i IN 1..100 LOOP
    INSERT INTO hie_patients VALUES (
      i, 'Synthetic Patient ' || TO_CHAR(i),
      DATE '1945-01-01' + MOD(i * 263, 23000),
      CASE WHEN MOD(i,2)=0 THEN 'F' ELSE 'M' END,
      LPAD(TO_CHAR(33000 + MOD(i*17, 500)),5,'0')
    );
    INSERT INTO hie_patient_profiles(patient_id, profile_json)
    VALUES (i, JSON_OBJECT(
      'smoking_status' VALUE CASE WHEN MOD(i,5)=0 THEN 'Current' WHEN MOD(i,5)=1 THEN 'Former' ELSE 'Never' END,
      'bmi' VALUE ROUND(20 + MOD(i*7, 190)/10,1),
      'exercise_days_per_week' VALUE MOD(i*3,8),
      'allergies' VALUE CASE WHEN MOD(i,9)=0 THEN 'Penicillin' WHEN MOD(i,8)=0 THEN 'Pollen' ELSE 'None reported' END,
      'family_history' VALUE CASE WHEN MOD(i,4)=0 THEN 'Diabetes' WHEN MOD(i,7)=0 THEN 'Heart disease' ELSE 'None reported' END,
      'alcohol_use' VALUE CASE WHEN MOD(i,6)=0 THEN 'Frequent' ELSE 'Occasional or none' END
      RETURNING JSON
    ));
  END LOOP;
  FOR i IN 1..12 LOOP
    INSERT INTO hie_providers VALUES (i, 'Provider '||i,
      CASE MOD(i,4) WHEN 0 THEN 'Cardiology' WHEN 1 THEN 'Primary Care' WHEN 2 THEN 'Pulmonology' ELSE 'Internal Medicine' END);
  END LOOP;
END;
/
INSERT INTO hie_diagnoses VALUES (1, 'J10.1', 'Influenza', 'Respiratory');
INSERT INTO hie_diagnoses VALUES (2, 'J06.9', 'Upper respiratory infection', 'Respiratory');
INSERT INTO hie_diagnoses VALUES (3, 'J45.909', 'Asthma', 'Respiratory');
INSERT INTO hie_diagnoses VALUES (4, 'E11.9', 'Type 2 diabetes', 'Metabolic');
INSERT INTO hie_diagnoses VALUES (5, 'I10', 'Hypertension', 'Cardiovascular');
INSERT INTO hie_diagnoses VALUES (6, 'I25.10', 'Coronary artery disease', 'Cardiovascular');
INSERT INTO hie_diagnoses VALUES (7, 'E78.5', 'Hyperlipidemia', 'Metabolic');
INSERT INTO hie_diagnoses VALUES (8, 'M54.50', 'Low back pain', 'Musculoskeletal');
INSERT INTO hie_diagnoses VALUES (9, 'K21.9', 'Reflux disease', 'Digestive');
INSERT INTO hie_diagnoses VALUES (10, 'F41.9', 'Anxiety', 'Behavioral');
INSERT INTO hie_diagnoses VALUES (11, 'N39.0', 'Urinary tract infection', 'Infectious');
INSERT INTO hie_diagnoses VALUES (12, 'R51.9', 'Headache', 'General');
INSERT INTO hie_treatments VALUES (1, 'Routine consultation', 'Consultation');
INSERT INTO hie_treatments VALUES (2, 'Blood panel', 'Laboratory');
INSERT INTO hie_treatments VALUES (3, 'Chest radiograph', 'Imaging');
INSERT INTO hie_treatments VALUES (4, 'ECG', 'Diagnostic');
INSERT INTO hie_treatments VALUES (5, 'Respiratory therapy', 'Therapy');
INSERT INTO hie_treatments VALUES (6, 'Diabetes education', 'Education');
INSERT INTO hie_treatments VALUES (7, 'Physical therapy', 'Therapy');
INSERT INTO hie_treatments VALUES (8, 'IV fluids', 'Therapy');
INSERT INTO hie_treatments VALUES (9, 'Ultrasound', 'Imaging');
INSERT INTO hie_treatments VALUES (10, 'Follow-up counseling', 'Consultation');
INSERT INTO hie_medications VALUES (1, 'Metformin', 'Antidiabetic');
INSERT INTO hie_medications VALUES (2, 'Lisinopril', 'Antihypertensive');
INSERT INTO hie_medications VALUES (3, 'Atorvastatin', 'Lipid lowering');
INSERT INTO hie_medications VALUES (4, 'Albuterol', 'Bronchodilator');
INSERT INTO hie_medications VALUES (5, 'Oseltamivir', 'Antiviral');
INSERT INTO hie_medications VALUES (6, 'Omeprazole', 'Acid suppression');
INSERT INTO hie_medications VALUES (7, 'Acetaminophen', 'Analgesic');
INSERT INTO hie_medications VALUES (8, 'Amoxicillin', 'Antibiotic');
INSERT INTO hie_medications VALUES (9, 'Ibuprofen', 'Analgesic');
INSERT INTO hie_medications VALUES (10, 'Cetirizine', 'Antihistamine');
-- 250 encounters: varied seasons, providers, patient mix and financial measures.
-- Winter respiratory signal: primary diagnosis 1 or 2 is assigned more often in Dec-Feb.
DECLARE
  v_dt DATE;
  v_type VARCHAR2(20);
  v_diag NUMBER;
BEGIN
  FOR i IN 1..250 LOOP
    v_dt := DATE '2023-01-01' + MOD((i-1)*37,1095);
    v_type := CASE MOD(i,10) WHEN 0 THEN 'Inpatient' WHEN 1 THEN 'Emergency' WHEN 2 THEN 'Emergency' ELSE 'Outpatient' END;
    INSERT INTO hie_encounters VALUES (
      i, 1 + MOD(i*13,100), 1 + MOD(i*7,12), v_dt,
      CASE v_type WHEN 'Inpatient' THEN 400 + MOD(i*13,301)
                  WHEN 'Emergency' THEN 90 + MOD(i*7,121)
                  ELSE 20 + MOD(i*11,71) END,
      v_type,
      CASE v_type WHEN 'Inpatient' THEN 3200 + MOD(i*127,3000)
                  WHEN 'Emergency' THEN 650 + MOD(i*53,1000)
                  ELSE 110 + MOD(i*29,390) END
    );
    v_diag := CASE WHEN EXTRACT(MONTH FROM v_dt) IN (12,1,2) AND MOD(i,3) <> 0
                   THEN 1 + MOD(i,2)
                   ELSE 3 + MOD(i*7,10) END;
    INSERT INTO hie_encounter_diagnoses VALUES(i,v_diag,'Y');
    IF i <= 20 THEN
      INSERT INTO hie_encounter_diagnoses VALUES(i, CASE WHEN v_diag=5 THEN 4 ELSE 5 END,'N');
    END IF;
    IF i <= 120 THEN
      INSERT INTO hie_encounter_treatments VALUES(i, 1 + MOD(i*3,10));
    END IF;
    IF i <= 60 THEN
      INSERT INTO hie_encounter_medications VALUES(i, 1 + MOD(i*7,10));
    END IF;
  END LOOP;
END;
/
COMMIT;
-- Total rows: 100 + 100 + 12 + 12 + 10 + 10 + 250 + 270 + 120 + 60 = 944.

-- =====================================================================
-- Healthcare Insights Engine | Star Schema & OLAP section
-- 06_olap_star_schema.sql
-- Oracle FreeSQL / Oracle Database 23ai or later
--
-- Builds the physical star schema (data warehouse layer) and loads it
-- from the OLTP tables with INSERT ... SELECT (the ETL step).
--
--   Fact tables (2)        Grain
--   DW_FACT_ENCOUNTERS     one row per encounter (visit), primary diagnosis only
--   DW_FACT_TREATMENTS     one row per treatment given on an encounter
--
--   Dimension tables (6)   Hierarchy (top -> bottom)
--   DW_DIM_TIME            Year > Quarter > Month > Day   |  Season > Month of year > Day
--   DW_DIM_PATIENT         Age group > Patient            |  Smoking status > Patient
--   DW_DIM_PROVIDER        Service line > Specialty > Provider
--   DW_DIM_DIAGNOSIS       Category > Diagnosis           |  Condition type > Diagnosis
--   DW_DIM_ENCOUNTER_TYPE  Care setting > Encounter type
--   DW_DIM_TREATMENT       Treatment category > Treatment
--
-- All objects use the DW_ prefix so nothing clashes with the HIE_ tables
-- or the HIE_DIM_/HIE_FACT_ views in 03_analytics_and_duality.sql.
-- The OLTP tables are only READ. Nothing in 01-05 is changed.
--
-- Run order: 01_schema_oltp -> 02_seed_data -> 06 (this file) -> 07 -> 08
-- Tested in Oracle FreeSQL (Oracle AI Database 26ai), November 2026.
-- Use Run Script (F5). Adds 1,096 + 100 + 12 + 12 + 3 + 10 + 250 + 120
-- = 1,603 rows of warehouse data.
-- =====================================================================

-- Optional clean start (only if the DW tables already exist). Facts first.
-- DROP TABLE dw_fact_treatments    PURGE;
-- DROP TABLE dw_fact_encounters    PURGE;
-- DROP TABLE dw_dim_treatment      PURGE;
-- DROP TABLE dw_dim_encounter_type PURGE;
-- DROP TABLE dw_dim_diagnosis      PURGE;
-- DROP TABLE dw_dim_provider       PURGE;
-- DROP TABLE dw_dim_patient        PURGE;
-- DROP TABLE dw_dim_time           PURGE;

-- ---------------------------------------------------------------------
-- 1. Dimension tables
--    Surrogate keys (_key) are separate from the OLTP natural keys (_id),
--    so the warehouse does not depend on source system IDs.
--    Time uses a "smart" YYYYMMDD key, the usual standard for date dimensions.
-- ---------------------------------------------------------------------
CREATE TABLE dw_dim_time (
  time_key         NUMBER(8)    CONSTRAINT pk_dw_dim_time PRIMARY KEY,   -- YYYYMMDD
  full_date        DATE         NOT NULL CONSTRAINT uq_dw_dim_time_date UNIQUE,
  day_label        VARCHAR2(10) NOT NULL,                                -- 2024-01-15
  day_name         VARCHAR2(9)  NOT NULL,                                -- Monday
  day_of_week      NUMBER(1)    NOT NULL,                                -- 1 = Monday ... 7 = Sunday
  is_weekend       CHAR(1)      NOT NULL CONSTRAINT ck_dw_time_weekend CHECK (is_weekend IN ('Y','N')),
  iso_week         NUMBER(2)    NOT NULL,
  month_key        NUMBER(6)    NOT NULL,                                -- 202401
  month_label      VARCHAR2(8)  NOT NULL,                                -- Jan 2024
  month_num        NUMBER(2)    NOT NULL,                                -- 1..12 (month of year)
  month_name       VARCHAR2(9)  NOT NULL,                                -- January
  month_short      VARCHAR2(3)  NOT NULL,                                -- Jan
  quarter_key      NUMBER(5)    NOT NULL,                                -- 20241
  quarter_label    VARCHAR2(7)  NOT NULL,                                -- 2024-Q1
  quarter_num      NUMBER(1)    NOT NULL,
  calendar_year    NUMBER(4)    NOT NULL,
  year_label       VARCHAR2(4)  NOT NULL,
  season           VARCHAR2(6)  NOT NULL
                   CONSTRAINT ck_dw_time_season CHECK (season IN ('Winter','Spring','Summer','Fall')),
  season_order     NUMBER(1)    NOT NULL                                 -- 1 Winter .. 4 Fall
);

CREATE TABLE dw_dim_patient (
  patient_key      NUMBER(6) GENERATED BY DEFAULT ON NULL AS IDENTITY
                   CONSTRAINT pk_dw_dim_patient PRIMARY KEY,
  patient_id       NUMBER(6)    NOT NULL CONSTRAINT uq_dw_dim_patient_nk UNIQUE,
  patient_label    VARCHAR2(20) NOT NULL,              -- de-identified: no name in the warehouse
  sex              CHAR(1),
  sex_desc         VARCHAR2(6),
  birth_year       NUMBER(4)    NOT NULL,
  age_years        NUMBER(3)    NOT NULL,              -- age on 2025-12-31 (end of data period)
  age_group        VARCHAR2(5)  NOT NULL,              -- 18-34, 35-49, 50-64, 65+
  age_group_order  NUMBER(1)    NOT NULL,
  zip_code         CHAR(5)      NOT NULL,
  zip3             CHAR(3)      NOT NULL,              -- 3-digit ZIP area
  smoking_status   VARCHAR2(20) NOT NULL,              -- from profile_json (JSON document store)
  bmi              NUMBER(4,1),
  bmi_category     VARCHAR2(12) NOT NULL,
  exercise_days    NUMBER(1),
  alcohol_use      VARCHAR2(30),
  family_history   VARCHAR2(30)
);

CREATE TABLE dw_dim_provider (
  provider_key     NUMBER(4) GENERATED BY DEFAULT ON NULL AS IDENTITY
                   CONSTRAINT pk_dw_dim_provider PRIMARY KEY,
  provider_id      NUMBER(4)    NOT NULL CONSTRAINT uq_dw_dim_provider_nk UNIQUE,
  provider_name    VARCHAR2(80) NOT NULL,
  specialty        VARCHAR2(40) NOT NULL,
  service_line     VARCHAR2(30) NOT NULL               -- Primary Care Services / Specialty Care
);

CREATE TABLE dw_dim_diagnosis (
  diagnosis_key    NUMBER(4) GENERATED BY DEFAULT ON NULL AS IDENTITY
                   CONSTRAINT pk_dw_dim_diagnosis PRIMARY KEY,
  diagnosis_id     NUMBER(4)    NOT NULL CONSTRAINT uq_dw_dim_diagnosis_nk UNIQUE,
  diagnosis_code   VARCHAR2(12) NOT NULL,
  diagnosis_name   VARCHAR2(80) NOT NULL,
  category         VARCHAR2(40) NOT NULL,
  condition_type   VARCHAR2(7)  NOT NULL
                   CONSTRAINT ck_dw_diag_condition CHECK (condition_type IN ('Chronic','Acute'))
);

CREATE TABLE dw_dim_encounter_type (
  enc_type_key     NUMBER(2) GENERATED BY DEFAULT ON NULL AS IDENTITY
                   CONSTRAINT pk_dw_dim_encounter_type PRIMARY KEY,
  encounter_type   VARCHAR2(20) NOT NULL CONSTRAINT uq_dw_dim_enc_type_nk UNIQUE,
  care_setting     VARCHAR2(20) NOT NULL,              -- Ambulatory / Hospital
  acuity_rank      NUMBER(1)    NOT NULL               -- 1 Outpatient, 2 Emergency, 3 Inpatient
);

CREATE TABLE dw_dim_treatment (
  treatment_key    NUMBER(4) GENERATED BY DEFAULT ON NULL AS IDENTITY
                   CONSTRAINT pk_dw_dim_treatment PRIMARY KEY,
  treatment_id     NUMBER(4)    NOT NULL CONSTRAINT uq_dw_dim_treatment_nk UNIQUE,
  treatment_name   VARCHAR2(80) NOT NULL,
  treatment_category VARCHAR2(40) NOT NULL
);

-- ---------------------------------------------------------------------
-- 2. Fact tables
-- ---------------------------------------------------------------------
-- Grain: one row per encounter. Only the PRIMARY diagnosis is linked, so a
-- visit's cost is never counted twice when there are secondary diagnoses.
CREATE TABLE dw_fact_encounters (
  encounter_id       NUMBER(6) CONSTRAINT pk_dw_fact_encounters PRIMARY KEY,  -- degenerate dimension
  time_key           NUMBER(8) NOT NULL CONSTRAINT fk_dw_fe_time      REFERENCES dw_dim_time(time_key),
  patient_key        NUMBER(6) NOT NULL CONSTRAINT fk_dw_fe_patient   REFERENCES dw_dim_patient(patient_key),
  provider_key       NUMBER(4) NOT NULL CONSTRAINT fk_dw_fe_provider  REFERENCES dw_dim_provider(provider_key),
  diagnosis_key      NUMBER(4) NOT NULL CONSTRAINT fk_dw_fe_diagnosis REFERENCES dw_dim_diagnosis(diagnosis_key),
  enc_type_key       NUMBER(2) NOT NULL CONSTRAINT fk_dw_fe_enc_type  REFERENCES dw_dim_encounter_type(enc_type_key),
  -- additive measures
  encounter_count    NUMBER(1)    DEFAULT 1 NOT NULL,
  duration_minutes   NUMBER(5)    NOT NULL,
  total_cost         NUMBER(10,2) NOT NULL,
  diagnosis_count    NUMBER(3)    NOT NULL,
  treatment_count    NUMBER(3)    NOT NULL,
  medication_count   NUMBER(3)    NOT NULL,
  -- non-additive measure (use AVG, not SUM)
  patient_age_at_visit NUMBER(3)  NOT NULL
);

-- Grain: one row per treatment line on an encounter. Used for treatment trends.
-- Factless-style fact: the measure is a count. Cost is not split per treatment
-- because the OLTP system only records cost per visit.
CREATE TABLE dw_fact_treatments (
  encounter_id     NUMBER(6) NOT NULL,                                       -- degenerate dimension
  treatment_key    NUMBER(4) NOT NULL CONSTRAINT fk_dw_ft_treatment REFERENCES dw_dim_treatment(treatment_key),
  time_key         NUMBER(8) NOT NULL CONSTRAINT fk_dw_ft_time      REFERENCES dw_dim_time(time_key),
  patient_key      NUMBER(6) NOT NULL CONSTRAINT fk_dw_ft_patient   REFERENCES dw_dim_patient(patient_key),
  provider_key     NUMBER(4) NOT NULL CONSTRAINT fk_dw_ft_provider  REFERENCES dw_dim_provider(provider_key),
  diagnosis_key    NUMBER(4) NOT NULL CONSTRAINT fk_dw_ft_diagnosis REFERENCES dw_dim_diagnosis(diagnosis_key),
  enc_type_key     NUMBER(2) NOT NULL CONSTRAINT fk_dw_ft_enc_type  REFERENCES dw_dim_encounter_type(enc_type_key),
  treatment_count  NUMBER(1) DEFAULT 1 NOT NULL,
  CONSTRAINT pk_dw_fact_treatments PRIMARY KEY (encounter_id, treatment_key)
);

-- Indexes on fact foreign keys (star joins). On Enterprise Edition these would
-- usually be BITMAP indexes; B-tree indexes are used so the script runs anywhere.
CREATE INDEX dw_fe_time_ix      ON dw_fact_encounters (time_key);
CREATE INDEX dw_fe_patient_ix   ON dw_fact_encounters (patient_key);
CREATE INDEX dw_fe_provider_ix  ON dw_fact_encounters (provider_key);
CREATE INDEX dw_fe_diagnosis_ix ON dw_fact_encounters (diagnosis_key);
CREATE INDEX dw_fe_enc_type_ix  ON dw_fact_encounters (enc_type_key);
CREATE INDEX dw_ft_treatment_ix ON dw_fact_treatments (treatment_key);
CREATE INDEX dw_ft_time_ix      ON dw_fact_treatments (time_key);

COMMENT ON TABLE dw_dim_time           IS 'Calendar dimension, one row per day. Year>Quarter>Month>Day and Season>Month of year>Day';
COMMENT ON TABLE dw_dim_patient        IS 'De-identified patient dimension with lifestyle attributes from profile_json';
COMMENT ON TABLE dw_dim_provider       IS 'Provider dimension. Service line>Specialty>Provider';
COMMENT ON TABLE dw_dim_diagnosis      IS 'Diagnosis dimension. Category>Diagnosis and Condition type>Diagnosis';
COMMENT ON TABLE dw_dim_encounter_type IS 'Encounter type dimension. Care setting>Encounter type';
COMMENT ON TABLE dw_dim_treatment      IS 'Treatment dimension. Treatment category>Treatment';
COMMENT ON TABLE dw_fact_encounters    IS 'Fact: one row per encounter (primary diagnosis). Measures: cost, minutes, counts';
COMMENT ON TABLE dw_fact_treatments    IS 'Fact: one row per treatment line on an encounter';

-- ---------------------------------------------------------------------
-- 3. ETL: load dimensions from the OLTP tables
-- ---------------------------------------------------------------------
-- 3a. Time: every day of each calendar year that has encounters (2023-2025)
INSERT INTO dw_dim_time
WITH bounds AS (
  SELECT TRUNC(MIN(visit_date), 'YYYY')                   AS start_d,
         ADD_MONTHS(TRUNC(MAX(visit_date), 'YYYY'), 12) - 1 AS end_d
  FROM   hie_encounters
), days AS (
  SELECT b.start_d + LEVEL - 1 AS d
  FROM   bounds b
  CONNECT BY LEVEL <= b.end_d - b.start_d + 1
)
SELECT TO_NUMBER(TO_CHAR(d, 'YYYYMMDD')),
       d,
       TO_CHAR(d, 'YYYY-MM-DD'),
       TRIM(TO_CHAR(d, 'Day', 'NLS_DATE_LANGUAGE=ENGLISH')),
       TRUNC(d) - TRUNC(d, 'IW') + 1,
       CASE WHEN TRUNC(d) - TRUNC(d, 'IW') >= 5 THEN 'Y' ELSE 'N' END,
       TO_NUMBER(TO_CHAR(d, 'IW')),
       TO_NUMBER(TO_CHAR(d, 'YYYYMM')),
       TO_CHAR(d, 'Mon YYYY', 'NLS_DATE_LANGUAGE=ENGLISH'),
       EXTRACT(MONTH FROM d),
       TRIM(TO_CHAR(d, 'Month', 'NLS_DATE_LANGUAGE=ENGLISH')),
       TO_CHAR(d, 'Mon', 'NLS_DATE_LANGUAGE=ENGLISH'),
       EXTRACT(YEAR FROM d) * 10 + TO_NUMBER(TO_CHAR(d, 'Q')),
       TO_CHAR(d, 'YYYY') || '-Q' || TO_CHAR(d, 'Q'),
       TO_NUMBER(TO_CHAR(d, 'Q')),
       EXTRACT(YEAR FROM d),
       TO_CHAR(d, 'YYYY'),
       CASE WHEN EXTRACT(MONTH FROM d) IN (12, 1, 2) THEN 'Winter'
            WHEN EXTRACT(MONTH FROM d) IN (3, 4, 5)  THEN 'Spring'
            WHEN EXTRACT(MONTH FROM d) IN (6, 7, 8)  THEN 'Summer'
            ELSE 'Fall' END,
       CASE WHEN EXTRACT(MONTH FROM d) IN (12, 1, 2) THEN 1
            WHEN EXTRACT(MONTH FROM d) IN (3, 4, 5)  THEN 2
            WHEN EXTRACT(MONTH FROM d) IN (6, 7, 8)  THEN 3
            ELSE 4 END
FROM   days;

-- 3b. Patient: relational columns + lifestyle fields pulled out of the JSON profile.
--     Age is calculated on 2025-12-31, the last day of the data period.
INSERT INTO dw_dim_patient
  (patient_id, patient_label, sex, sex_desc, birth_year, age_years, age_group, age_group_order,
   zip_code, zip3, smoking_status, bmi, bmi_category, exercise_days, alcohol_use, family_history)
SELECT patient_id,
       'Patient ' || patient_id,
       sex,
       CASE sex WHEN 'F' THEN 'Female' WHEN 'M' THEN 'Male' END,
       EXTRACT(YEAR FROM birth_date),
       age_years,
       CASE WHEN age_years < 35 THEN '18-34' WHEN age_years < 50 THEN '35-49'
            WHEN age_years < 65 THEN '50-64' ELSE '65+' END,
       CASE WHEN age_years < 35 THEN 1 WHEN age_years < 50 THEN 2
            WHEN age_years < 65 THEN 3 ELSE 4 END,
       zip_code,
       SUBSTR(zip_code, 1, 3),
       NVL(smoking_status, 'Unknown'),
       bmi,
       CASE WHEN bmi IS NULL THEN 'Unknown' WHEN bmi < 25 THEN 'Normal'
            WHEN bmi < 30 THEN 'Overweight' ELSE 'Obese' END,
       exercise_days,
       alcohol_use,
       family_history
FROM (
  SELECT p.patient_id, p.sex, p.birth_date, p.zip_code,
         TRUNC(MONTHS_BETWEEN(DATE '2025-12-31', p.birth_date) / 12)      AS age_years,
         JSON_VALUE(pp.profile_json, '$.smoking_status')                  AS smoking_status,
         JSON_VALUE(pp.profile_json, '$.bmi' RETURNING NUMBER)            AS bmi,
         JSON_VALUE(pp.profile_json, '$.exercise_days_per_week' RETURNING NUMBER) AS exercise_days,
         JSON_VALUE(pp.profile_json, '$.alcohol_use')                     AS alcohol_use,
         JSON_VALUE(pp.profile_json, '$.family_history')                  AS family_history
  FROM   hie_patients p
  LEFT JOIN hie_patient_profiles pp ON pp.patient_id = p.patient_id
)
ORDER BY patient_id;

-- 3c. Provider: specialties grouped into two service lines
INSERT INTO dw_dim_provider (provider_id, provider_name, specialty, service_line)
SELECT provider_id, provider_name, specialty,
       CASE WHEN specialty IN ('Primary Care', 'Internal Medicine')
            THEN 'Primary Care Services' ELSE 'Specialty Care' END
FROM   hie_providers
ORDER  BY provider_id;

-- 3d. Diagnosis: adds chronic vs acute grouping
INSERT INTO dw_dim_diagnosis (diagnosis_id, diagnosis_code, diagnosis_name, category, condition_type)
SELECT diagnosis_id, diagnosis_code, diagnosis_name, category,
       CASE WHEN diagnosis_name IN ('Influenza', 'Upper respiratory infection',
                                    'Urinary tract infection', 'Headache', 'Low back pain')
            THEN 'Acute' ELSE 'Chronic' END
FROM   hie_diagnoses
ORDER  BY diagnosis_id;

-- 3e. Encounter type: the 3 allowed values from the OLTP check constraint
INSERT INTO dw_dim_encounter_type (encounter_type, care_setting, acuity_rank)
SELECT encounter_type,
       CASE encounter_type WHEN 'Outpatient' THEN 'Ambulatory' ELSE 'Hospital' END,
       CASE encounter_type WHEN 'Outpatient' THEN 1 WHEN 'Emergency' THEN 2 ELSE 3 END
FROM   (SELECT DISTINCT encounter_type FROM hie_encounters)
ORDER  BY 3;

-- 3f. Treatment
INSERT INTO dw_dim_treatment (treatment_id, treatment_name, treatment_category)
SELECT treatment_id, treatment_name, category
FROM   hie_treatments
ORDER  BY treatment_id;

-- ---------------------------------------------------------------------
-- 4. ETL: load facts (natural key -> surrogate key lookups)
-- ---------------------------------------------------------------------
INSERT INTO dw_fact_encounters
  (encounter_id, time_key, patient_key, provider_key, diagnosis_key, enc_type_key,
   encounter_count, duration_minutes, total_cost,
   diagnosis_count, treatment_count, medication_count, patient_age_at_visit)
SELECT e.encounter_id,
       TO_NUMBER(TO_CHAR(e.visit_date, 'YYYYMMDD')),
       dp.patient_key,
       dpr.provider_key,
       dd.diagnosis_key,
       det.enc_type_key,
       1,
       e.duration_minutes,
       e.total_cost,
       (SELECT COUNT(*) FROM hie_encounter_diagnoses  x WHERE x.encounter_id = e.encounter_id),
       (SELECT COUNT(*) FROM hie_encounter_treatments x WHERE x.encounter_id = e.encounter_id),
       (SELECT COUNT(*) FROM hie_encounter_medications x WHERE x.encounter_id = e.encounter_id),
       TRUNC(MONTHS_BETWEEN(e.visit_date, p.birth_date) / 12)
FROM   hie_encounters e
JOIN   hie_encounter_diagnoses ed ON ed.encounter_id = e.encounter_id AND ed.is_primary = 'Y'
JOIN   hie_patients            p  ON p.patient_id    = e.patient_id
JOIN   dw_dim_patient          dp ON dp.patient_id   = e.patient_id
JOIN   dw_dim_provider        dpr ON dpr.provider_id = e.provider_id
JOIN   dw_dim_diagnosis        dd ON dd.diagnosis_id = ed.diagnosis_id
JOIN   dw_dim_encounter_type  det ON det.encounter_type = e.encounter_type;

INSERT INTO dw_fact_treatments
  (encounter_id, treatment_key, time_key, patient_key, provider_key, diagnosis_key, enc_type_key, treatment_count)
SELECT et.encounter_id, dt.treatment_key, f.time_key, f.patient_key, f.provider_key,
       f.diagnosis_key, f.enc_type_key, 1
FROM   hie_encounter_treatments et
JOIN   dw_dim_treatment   dt ON dt.treatment_id = et.treatment_id
JOIN   dw_fact_encounters f  ON f.encounter_id  = et.encounter_id;

COMMIT;

-- ---------------------------------------------------------------------
-- 6. Refresh (optional): after new OLTP activity, clear the warehouse and
--    re-run sections 3 and 4. DELETE is used because TRUNCATE is blocked
--    on tables that are referenced by enabled foreign keys.
-- ---------------------------------------------------------------------
-- DELETE FROM dw_fact_treatments;    DELETE FROM dw_fact_encounters;
-- DELETE FROM dw_dim_treatment;      DELETE FROM dw_dim_encounter_type;
-- DELETE FROM dw_dim_diagnosis;      DELETE FROM dw_dim_provider;
-- DELETE FROM dw_dim_patient;        DELETE FROM dw_dim_time;
-- COMMIT;

--======================================================================
--JSON Views
--======================================================================
-- Execute after the schema and seed scripts.
-- Fully updatable JSON-relational duality view: relational profile JSON exposed as JSON documents.
CREATE OR REPLACE JSON RELATIONAL DUALITY VIEW hie_profile_dv AS
 SELECT JSON { '_id' : p.patient_id, 'historyAndLifestyle' : p.profile_json }
 FROM hie_patient_profiles p WITH UPDATE;
-- Encounter data exposed as structured JSON documents. Allows cost/duration updates.
CREATE OR REPLACE JSON RELATIONAL DUALITY VIEW hie_encounter_dv AS
 SELECT JSON { '_id' : e.encounter_id,
               'patientId' : e.patient_id WITH NOUPDATE,
               'providerId' : e.provider_id WITH NOUPDATE,
               'visitDate' : e.visit_date WITH NOUPDATE,
               'encounterType' : e.encounter_type WITH NOUPDATE,
               'durationMinutes' : e.duration_minutes,
               'totalCost' : e.total_cost }
 FROM hie_encounters e WITH UPDATE;


CREATE OR REPLACE JSON RELATIONAL DUALITY VIEW hie_patient_encounter_dv AS
SELECT JSON {
    '_id' : e.encounter_id,
    'visitDate' : e.visit_date,
    'encounterType' : e.encounter_type,
    'durationMinutes' : e.duration_minutes,
    'totalCost' : e.total_cost,

    'patient' : (
        SELECT JSON {
            'patientId' : p.patient_id,
            'fullName' : p.full_name,
            'birthDate' : p.birth_date,
            'sex' : p.sex,
            'zipCode' : p.zip_code,

            'profile' : (
                SELECT JSON {
                    'patientId' : pp.patient_id,
                    'historyAndLifestyle' : pp.profile_json
                }
                FROM hie_patient_profiles pp WITH UPDATE
                WHERE pp.patient_id = p.patient_id
            )
        }
        FROM hie_patients p
        WHERE p.patient_id = e.patient_id
    )
}
FROM hie_encounters e WITH UPDATE;