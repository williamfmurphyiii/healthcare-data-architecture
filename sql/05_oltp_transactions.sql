-- =====================================================================
-- Healthcare Insights Engine | Relational Database (OLTP) section
-- 05_oltp_transactions.sql
-- Run AFTER 01_schema_oltp.sql and 02_seed_data.sql.
-- Every change in this file is undone at the end, so the 944 seed rows
-- stay exactly the same for the OLAP and JSON/duality parts.
-- Run each part on its own (cursor in the statement + Run), or Part by
-- Part with Run Script (F5).
-- =====================================================================

-- ---------------------------------------------------------------------
-- PART A. Check the structure: constraints and row counts
-- ---------------------------------------------------------------------
-- A1. Constraints per table (P = primary key, R = foreign key, C = check/not null, U = unique)
SELECT table_name,
       SUM(CASE WHEN constraint_type = 'P' THEN 1 ELSE 0 END) AS pk,
       SUM(CASE WHEN constraint_type = 'R' THEN 1 ELSE 0 END) AS fk,
       SUM(CASE WHEN constraint_type = 'U' THEN 1 ELSE 0 END) AS uq,
       SUM(CASE WHEN constraint_type = 'C' AND constraint_name NOT LIKE 'SYS%' THEN 1 ELSE 0 END) AS named_checks
FROM   user_constraints
WHERE  table_name LIKE 'HIE\_%' ESCAPE '\'
GROUP  BY table_name
ORDER  BY table_name;

-- A2. Foreign keys: child -> parent and delete rule
SELECT c.table_name   AS child_table,
       c.constraint_name,
       p.table_name   AS parent_table,
       c.delete_rule
FROM   user_constraints c
JOIN   user_constraints p ON p.constraint_name = c.r_constraint_name
WHERE  c.constraint_type = 'R'
AND    c.table_name LIKE 'HIE\_%' ESCAPE '\'
ORDER  BY c.table_name;

-- A3. Row counts (expect 944 in total)
SELECT 'HIE_PATIENTS' AS table_name, COUNT(*) AS row_count FROM hie_patients
UNION ALL SELECT 'HIE_PATIENT_PROFILES',      COUNT(*) FROM hie_patient_profiles
UNION ALL SELECT 'HIE_PROVIDERS',             COUNT(*) FROM hie_providers
UNION ALL SELECT 'HIE_DIAGNOSES',             COUNT(*) FROM hie_diagnoses
UNION ALL SELECT 'HIE_TREATMENTS',            COUNT(*) FROM hie_treatments
UNION ALL SELECT 'HIE_MEDICATIONS',           COUNT(*) FROM hie_medications
UNION ALL SELECT 'HIE_ENCOUNTERS',            COUNT(*) FROM hie_encounters
UNION ALL SELECT 'HIE_ENCOUNTER_DIAGNOSES',   COUNT(*) FROM hie_encounter_diagnoses
UNION ALL SELECT 'HIE_ENCOUNTER_TREATMENTS',  COUNT(*) FROM hie_encounter_treatments
UNION ALL SELECT 'HIE_ENCOUNTER_MEDICATIONS', COUNT(*) FROM hie_encounter_medications;

-- ---------------------------------------------------------------------
-- PART B. A normal OLTP transaction: a new patient comes in for a visit
-- ---------------------------------------------------------------------
-- B1. Register the patient and the lifestyle profile
INSERT INTO hie_patients (patient_id, full_name, birth_date, sex, zip_code)
VALUES (101, 'Synthetic Patient 101', DATE '1990-04-15', 'F', '33612');

INSERT INTO hie_patient_profiles (patient_id, profile_json)
VALUES (101, JSON('{"smoking_status":"Never","bmi":24.5,"exercise_days_per_week":3,
                    "allergies":"None reported","family_history":"Diabetes",
                    "alcohol_use":"Occasional or none"}'));

-- B2. Record the visit, its diagnoses, treatment and medication
INSERT INTO hie_encounters (encounter_id, patient_id, provider_id, visit_date,
                            duration_minutes, encounter_type, total_cost)
VALUES (251, 101, 2, DATE '2025-12-30', 35, 'Outpatient', 240);

INSERT INTO hie_encounter_diagnoses (encounter_id, diagnosis_id, is_primary) VALUES (251, 1, 'Y');  -- Influenza
INSERT INTO hie_encounter_diagnoses (encounter_id, diagnosis_id, is_primary) VALUES (251, 12, 'N'); -- Headache
INSERT INTO hie_encounter_treatments (encounter_id, treatment_id)  VALUES (251, 1);  -- Routine consultation
INSERT INTO hie_encounter_medications (encounter_id, medication_id) VALUES (251, 5); -- Oseltamivir
COMMIT;

-- B3. Read it back with one join across the OLTP tables
SELECT e.encounter_id, p.full_name, pr.provider_name, pr.specialty,
       e.visit_date, e.encounter_type, e.total_cost,
       d.diagnosis_name, ed.is_primary,
       t.treatment_name, m.medication_name
FROM   hie_encounters e
JOIN   hie_patients  p  ON p.patient_id  = e.patient_id
JOIN   hie_providers pr ON pr.provider_id = e.provider_id
JOIN   hie_encounter_diagnoses ed ON ed.encounter_id = e.encounter_id
JOIN   hie_diagnoses d ON d.diagnosis_id = ed.diagnosis_id
LEFT JOIN hie_encounter_treatments  et ON et.encounter_id = e.encounter_id
LEFT JOIN hie_treatments  t ON t.treatment_id  = et.treatment_id
LEFT JOIN hie_encounter_medications em ON em.encounter_id = e.encounter_id
LEFT JOIN hie_medications m ON m.medication_id = em.medication_id
WHERE  e.encounter_id = 251
ORDER  BY ed.is_primary DESC;

-- B4. Update: billing corrects the cost of the visit
UPDATE hie_encounters SET total_cost = 265 WHERE encounter_id = 251;
COMMIT;
SELECT encounter_id, total_cost FROM hie_encounters WHERE encounter_id = 251;

-- ---------------------------------------------------------------------
-- PART C. Constraint tests: EVERY statement below SHOULD FAIL.
-- The error message proves the database protects the data.
-- ---------------------------------------------------------------------
-- C1. Foreign key: patient 999 does not exist           -> ORA-02291 (FK_HIE_ENC_PATIENT)
INSERT INTO hie_encounters VALUES (252, 999, 1, DATE '2025-12-31', 30, 'Outpatient', 150);

-- C2. Check: encounter type not in the allowed list     -> ORA-02290 (CK_HIE_ENC_TYPE)
INSERT INTO hie_encounters VALUES (252, 101, 1, DATE '2025-12-31', 30, 'Telehealth', 150);

-- C3. Check: a visit cannot last 0 minutes              -> ORA-02290 (CK_HIE_ENC_DURATION)
UPDATE hie_encounters SET duration_minutes = 0 WHERE encounter_id = 251;

-- C4. Check: cost cannot be negative                    -> ORA-02290 (CK_HIE_ENC_COST)
UPDATE hie_encounters SET total_cost = -50 WHERE encounter_id = 251;

-- C5. Check: ZIP code must be 5 digits                  -> ORA-02290 (CK_HIE_PATIENTS_ZIP)
UPDATE hie_patients SET zip_code = '336A2' WHERE patient_id = 101;

-- C6. Unique: diagnosis code I10 already exists         -> ORA-00001 (UQ_HIE_DIAGNOSES_CODE)
INSERT INTO hie_diagnoses VALUES (13, 'I10', 'Duplicate hypertension', 'Cardiovascular');

-- C7. Business rule: encounter 251 already has a primary diagnosis
--                                                        -> ORA-00001 (HIE_ED_ONE_PRIMARY_UX)
INSERT INTO hie_encounter_diagnoses VALUES (251, 3, 'Y');

-- C8. Delete rule: patient 14 still has 3 encounters    -> ORA-02292 (FK_HIE_ENC_PATIENT)
DELETE FROM hie_patients WHERE patient_id = 14;

-- ---------------------------------------------------------------------
-- PART D. Clean up: remove the test patient and visit
-- ON DELETE CASCADE removes the junction rows and the profile for us.
-- ---------------------------------------------------------------------
DELETE FROM hie_encounters WHERE encounter_id = 251;  -- also removes 2 diagnosis, 1 treatment, 1 medication rows
DELETE FROM hie_patients   WHERE patient_id   = 101;  -- also removes the JSON profile
COMMIT;

-- Back to the original 944 rows
SELECT (SELECT COUNT(*) FROM hie_patients) + (SELECT COUNT(*) FROM hie_patient_profiles)
     + (SELECT COUNT(*) FROM hie_providers) + (SELECT COUNT(*) FROM hie_diagnoses)
     + (SELECT COUNT(*) FROM hie_treatments) + (SELECT COUNT(*) FROM hie_medications)
     + (SELECT COUNT(*) FROM hie_encounters) + (SELECT COUNT(*) FROM hie_encounter_diagnoses)
     + (SELECT COUNT(*) FROM hie_encounter_treatments) + (SELECT COUNT(*) FROM hie_encounter_medications)
       AS total_rows
FROM dual;

-- ---------------------------------------------------------------------
-- PART E. Everyday OLTP read queries (front desk / clinic screens)
-- ---------------------------------------------------------------------
-- E1. Visit history for one patient (patient 14 has 3 visits)
SELECT e.encounter_id, e.visit_date, e.encounter_type, pr.specialty,
       d.diagnosis_name AS primary_diagnosis, e.duration_minutes, e.total_cost
FROM   hie_encounters e
JOIN   hie_providers pr ON pr.provider_id = e.provider_id
JOIN   hie_encounter_diagnoses ed ON ed.encounter_id = e.encounter_id AND ed.is_primary = 'Y'
JOIN   hie_diagnoses d ON d.diagnosis_id = ed.diagnosis_id
WHERE  e.patient_id = 14
ORDER  BY e.visit_date;

-- E2. Provider workload: visits and average cost per provider
SELECT pr.provider_id, pr.provider_name, pr.specialty,
       COUNT(e.encounter_id) AS visits,
       ROUND(AVG(e.total_cost), 2) AS avg_cost
FROM   hie_providers pr
LEFT JOIN hie_encounters e ON e.provider_id = pr.provider_id
GROUP  BY pr.provider_id, pr.provider_name, pr.specialty
ORDER  BY pr.provider_id;

-- E3. Data quality check: every encounter has exactly one primary diagnosis
SELECT COUNT(*) AS encounters_without_one_primary
FROM   hie_encounters e
WHERE  (SELECT COUNT(*) FROM hie_encounter_diagnoses ed
        WHERE ed.encounter_id = e.encounter_id AND ed.is_primary = 'Y') <> 1;
