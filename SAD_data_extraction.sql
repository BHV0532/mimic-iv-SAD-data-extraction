-- ===================================================================
-- Sepsis-associated Delirium (SAD) Cohort Data Extraction
-- Based on MIMIC-IV database
-- ===================================================================

-- Step 1: Set search path
SET search_path TO mimiciv_derived, mimiciv_icu, mimiciv_hosp, public;

-- Step 2: Create base cohort for sepsis patients (first ICU admission, age ≥18, ICU stay ≥24h)
DROP TABLE IF EXISTS sad_cohort_base;
CREATE TABLE sad_cohort_base AS
WITH first_icu AS (
    SELECT 
        subject_id, 
        hadm_id, 
        stay_id, 
        intime, 
        outtime, 
        los,
        ROW_NUMBER() OVER (PARTITION BY subject_id ORDER BY intime) AS icu_order
    FROM icustays
),
sepsis_patients AS (
    SELECT DISTINCT stay_id
    FROM sepsis3
)
SELECT 
    fi.subject_id,
    fi.hadm_id,
    fi.stay_id,
    fi.intime AS icu_intime,
    fi.outtime AS icu_outtime,
    fi.los AS icu_los,
    pat.anchor_age AS age,
    pat.gender,
    adm.race AS ethnicity,
    adm.marital_status,
    adm.insurance,
    adm.admission_type,
    adm.admission_location,
    adm.discharge_location,
    adm.hospital_expire_flag,
    adm.deathtime,
    pat.dod AS death_time,
    fi.icu_order
FROM first_icu fi
JOIN patients pat ON fi.subject_id = pat.subject_id
JOIN admissions adm ON fi.hadm_id = adm.hadm_id
WHERE fi.icu_order = 1
    AND fi.los >= 1
    AND pat.anchor_age >= 18
    AND fi.stay_id IN (SELECT stay_id FROM sepsis_patients);

-- Create indexes for performance
CREATE INDEX idx_sad_cohort_base_stay ON sad_cohort_base(stay_id);
CREATE INDEX idx_sad_cohort_base_subject ON sad_cohort_base(subject_id);

-- Step 3: Extract sepsis diagnosis information
DROP TABLE IF EXISTS sad_sepsis_info;
CREATE TABLE sad_sepsis_info AS
SELECT 
    s3.stay_id,
    MIN(s3.sofa_time) AS sepsis_time, 
    MIN(s3.suspected_infection_time) AS suspicion_time, 
    MAX(s3.sofa_score) AS sofa_score
FROM sepsis3 s3
JOIN sad_cohort_base cb ON s3.stay_id = cb.stay_id
GROUP BY s3.stay_id;

CREATE INDEX idx_sad_sepsis_info_stay ON sad_sepsis_info(stay_id);

-- Step 4: Extract delirium assessment data
DROP TABLE IF EXISTS sad_delirium_features;
CREATE TABLE sad_delirium_features AS
SELECT DISTINCT
    cb.stay_id,
    ce.charttime,
    ce.itemid,
    ce.valuenum,
    CASE WHEN ce.itemid IN (228337, 228300, 229326) THEN 1 ELSE 0 END AS feat1,
    CASE WHEN ce.itemid IN (228336, 228301, 229325) THEN 1 ELSE 0 END AS feat2,
    CASE WHEN ce.itemid IN (228335, 228303, 229324) THEN 1 ELSE 0 END AS feat3,
    CASE WHEN ce.itemid IN (228302, 228334) THEN 1 ELSE 0 END AS feat4
FROM sad_cohort_base cb
JOIN chartevents ce ON cb.hadm_id = ce.hadm_id
WHERE ce.itemid IN (
    228337, 228300, 229326, 
    228336, 228301, 229325, 
    228335, 228303, 229324, 
    228302, 228334
)
AND ce.charttime >= cb.icu_intime
AND ce.charttime < cb.icu_outtime
AND ce.value NOT ILIKE '%Unable to Assess%'
AND ce.valuenum IS NOT NULL;

CREATE INDEX idx_delirium_features_stay_time ON sad_delirium_features(stay_id, charttime);

-- Step 5: Determine delirium and SAD status
DROP TABLE IF EXISTS sad_delirium_first;
CREATE TABLE sad_delirium_first AS
WITH delirium_assessment AS (
    SELECT 
        stay_id,
        charttime,
        COALESCE(MAX(feat1), 0) AS feat1,
        COALESCE(MAX(feat2), 0) AS feat2,
        COALESCE(MAX(feat3), 0) AS feat3,
        COALESCE(MAX(feat4), 0) AS feat4
    FROM sad_delirium_features
    GROUP BY stay_id, charttime
),
cam_evaluation AS (
    SELECT 
        stay_id,
        charttime,
        CASE 
            WHEN (feat1 + feat2 + feat3 >= 3) OR (feat1 + feat2 + feat4 >= 3) 
            THEN 1 ELSE 0 
        END AS cam_positive
    FROM delirium_assessment
)
SELECT 
    stay_id,
    MIN(CASE WHEN cam_positive = 1 THEN charttime END) AS delirium_time,
    MAX(cam_positive) AS delirium_positive
FROM cam_evaluation
GROUP BY stay_id;

CREATE INDEX idx_delirium_first_stay ON sad_delirium_first(stay_id);

-- Step 6: Final cohort with SAD status and delirium timing
DROP TABLE IF EXISTS sad_cohort_final;
CREATE TABLE sad_cohort_final AS
WITH sad_status AS (
    SELECT 
        cb.stay_id,
        cb.subject_id,
        cb.hadm_id,
        cb.icu_intime,
        cb.icu_outtime,
        cb.icu_los,
        cb.age,
        cb.gender,
        cb.ethnicity,
        cb.marital_status,
        cb.insurance,
        cb.admission_type,
        cb.admission_location,
        cb.discharge_location,
        cb.hospital_expire_flag,
        cb.deathtime,
        cb.death_time,
        si.sepsis_time,
        si.suspicion_time,
        si.sofa_score,
        df.delirium_time,
        df.delirium_positive,
        CASE 
            WHEN df.delirium_positive = 1 AND df.delirium_time < si.sepsis_time THEN 1 
            ELSE 0 
        END AS delirium_before_sepsis,
        CASE 
            WHEN df.delirium_positive = 1 AND df.delirium_time > si.sepsis_time THEN 1 
            WHEN df.delirium_positive = 0 THEN 0
            ELSE NULL
        END AS sad,
        CASE 
            WHEN df.delirium_time IS NOT NULL AND si.sepsis_time IS NOT NULL
            THEN EXTRACT(EPOCH FROM (df.delirium_time - si.sepsis_time)) / 3600.0
            ELSE NULL 
        END AS sepsis_to_delirium_hours
    FROM sad_cohort_base cb
    JOIN sad_sepsis_info si ON cb.stay_id = si.stay_id
    LEFT JOIN sad_delirium_first df ON cb.stay_id = df.stay_id
)
SELECT *
FROM sad_status
WHERE delirium_before_sepsis = 0;

CREATE INDEX idx_sad_final_stay ON sad_cohort_final(stay_id);
CREATE INDEX idx_sad_final_subject ON sad_cohort_final(subject_id);
CREATE INDEX idx_sad_final_sad ON sad_cohort_final(sad);

-- Step 7: Extract outcome information
DROP TABLE IF EXISTS sad_outcomes;
CREATE TABLE sad_outcomes AS
WITH death_events AS (
    SELECT 
        stay_id,
        subject_id,
        hadm_id,
        icu_intime,
        icu_outtime,
        sepsis_time,
        delirium_time,
        sad,
        hospital_expire_flag,
        deathtime,
        death_time,
        CASE 
            WHEN deathtime BETWEEN icu_intime AND icu_outtime THEN 1 
            ELSE 0 
        END AS icu_death,
        CASE 
            WHEN death_time IS NOT NULL 
                 AND death_time <= icu_intime + INTERVAL '30 days' THEN 1 
            ELSE 0 
        END AS death_30d,
        CASE 
            WHEN death_time IS NOT NULL 
                 AND death_time <= icu_intime + INTERVAL '60 days' THEN 1 
            ELSE 0 
        END AS death_60d,
        CASE 
            WHEN death_time IS NOT NULL 
                 AND death_time <= icu_intime + INTERVAL '90 days' THEN 1 
            ELSE 0 
        END AS death_90d
    FROM sad_cohort_final
)
SELECT * FROM death_events;

CREATE INDEX idx_sad_outcomes_stay ON sad_outcomes(stay_id);

-- Step 8: Final cohort for analysis
DROP TABLE IF EXISTS sad_final_cohort;
CREATE TABLE sad_final_cohort AS
SELECT 
    so.stay_id,
    so.subject_id,
    so.hadm_id,
    so.icu_intime,
    so.icu_outtime,
    so.icu_los,
    so.age,
    so.gender,
    so.ethnicity,
    so.marital_status,
    so.insurance,
    so.admission_type,
    so.admission_location,
    so.discharge_location,
    so.sepsis_time,
    so.suspicion_time,
    so.delirium_time,
    so.sad,
    so.sofa_score,
    so.hospital_expire_flag,
    so.icu_death,
    so.death_30d,
    so.death_60d,
    so.death_90d
FROM sad_outcomes so;

-- Create indexes for final cohort
CREATE INDEX idx_sad_final_cohort_stay ON sad_final_cohort(stay_id);

-- End of the SQL processing script
