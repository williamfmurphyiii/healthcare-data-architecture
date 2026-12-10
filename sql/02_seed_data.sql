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
