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
