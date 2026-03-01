# Sepsis-Associated Delirium Data Extraction from MIMIC-IV

&#x20;

This repository contains SQL code designed to extract data related to Sepsis-Associated Delirium (SAD) from the MIMIC-IV database. The extracted data includes patient demographics, sepsis diagnosis, delirium features, treatment information, and patient outcomes. The SQL code can be executed in a PostgreSQL-compatible environment, such as Navicat, and is optimized for use with the MIMIC-IV database.

## Overview

The SQL code is organized into multiple steps, each responsible for extracting specific subsets of data:

1. Step 1: Set the search path for MIMIC-IV schema.

2. Step 2: Create the base cohort of sepsis patients (first ICU admission, age ≥18, ICU stay ≥24 hours).

3. Step 3: Extract sepsis diagnosis data, including SOFA score.

4. Step 4: Extract CAM-ICU features for delirium assessment.

5. Step 5: Determine SAD status based on delirium and sepsis time.

6. Step 6: Extract patient outcomes, including mortality and survival data.

7. Step 7: Extract laboratory values (HDL, LDL, triglycerides, glucose, etc.) within the ICU stay.

8. Step 8: Combine all data into a final cohort for analysis.

## Requirements

* PostgreSQL: This code is designed for use with PostgreSQL.

* MIMIC-IV Database: You must have access to the MIMIC-IV database, which contains de-identified data on ICU patients.

* Navicat (or similar PostgreSQL-compatible tools): These tools are recommended for executing the SQL queries.

## How to Use

1. Setup: Ensure that you have access to the MIMIC-IV database and the appropriate permissions to execute SQL queries.

2. Execute Code: Run the SQL queries step by step in a PostgreSQL-compatible environment like Navicat or any other SQL interface.

3. Check Output: The final cohort will be stored in the sad_final_cohort table. You can use this data for further analysis.

4. Performance Optimization: The SQL code includes the creation of indexes on key columns to improve query performance.

5. Post-Execution Verification: After each segment of code is executed, verify that the expected data is extracted (e.g., check the number of patients, the distribution of key variables).

## Indexes and Performance

To improve performance, indexes are created in key tables like sad_cohort_base, sad_sepsis_info, and sad_final_cohort. These indexes are especially useful when querying large datasets in MIMIC-IV.

## License

This repository is provided for educational and research purposes. The code is open-source and available under the MIT License.

## Acknowledgements

We would like to thank the team at the Laboratory of Computational Physiology at the Massachusetts Institute of Technology for developing and maintaining the MIMIC-IV database.
