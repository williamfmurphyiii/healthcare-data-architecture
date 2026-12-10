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
-- Cube-style aggregation using the physical OLAP star schema.
SELECT
    t.calendar_year,
    t.month_num AS calendar_month,
    d.category,
    COUNT(*) AS encounter_count,
    ROUND(AVG(f.total_cost), 2) AS avg_cost,
    SUM(f.total_cost) AS sum_cost
FROM dw_fact_encounters f
JOIN dw_dim_time t
    ON t.time_key = f.time_key
JOIN dw_dim_diagnosis d
    ON d.diagnosis_key = f.diagnosis_key
GROUP BY ROLLUP(
    t.calendar_year,
    t.month_num,
    d.category
)
ORDER BY
    t.calendar_year NULLS LAST,
    t.month_num NULLS LAST;

SELECT JSON_SERIALIZE(p.data)
FROM hie_profile_dv p;

SELECT JSON_SERIALIZE(e.data)
FROM hie_encounter_dv e;

UPDATE hie_profile_dv p
SET p.data = JSON_TRANSFORM(
    p.data,
    SET '$.historyAndLifestyle.testUpdate' = 'Success'
)
WHERE JSON_VALUE(p.data, '$._id' RETURNING NUMBER) = 1;

SELECT JSON_SERIALIZE(data PRETTY)
FROM hie_profile_dv
WHERE JSON_VALUE(data, '$._id' RETURNING NUMBER) = 1;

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

SELECT JSON_SERIALIZE(d.data PRETTY) AS patient_record
FROM hie_patient_encounter_dv d
WHERE ROWNUM <= 3;

-- Update patient 1's JSON profile
UPDATE hie_profile_dv p
SET data = JSON_TRANSFORM(
    data,
    SET '$.historyAndLifestyle.test_update' = 'Success'
)
WHERE p.data."_id" = 1;

-- Verify the update
SELECT JSON_SERIALIZE(p.data PRETTY)
FROM hie_profile_dv p
WHERE p.data."_id" = 1;
