/*


Part 1 Cleaning

 - Initial checks
 - Nulls
 - Duplicates & double bookings
 - Data types & string manipulation
 - Engineering num_people column
 - Engineering arrival_date, checkout_date, & length_of_stay 
 - Distribution, spread
 - Outliers
 - Imputing nulls
 - Engineering revenue column


*/


-- ================================================================================
-- Initial checks
-- ================================================================================

-- Staging table
CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging AS
SELECT * FROM `project2610-511002`.noshow.raw;


SELECT * FROM `project2610-511002`.noshow.staging;


SELECT COUNT(*) FROM `project2610-511002`.noshow.staging;
-- 119391 rows, 15 columns with booking details.
-- Primary key is booking_id, target variable is no_show (1: guest did not show. 0: guest showed.)


SELECT column_name, data_type
FROM `project2610-511002.noshow.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'staging';


/*
Initial thoughts:

Check data types: 
no_show, arrival_day, checkout_day, num_adults, num_children.

String manipulation:
 - first_time change to bool.
 - price needs to be standardised & changed to float.
 - arrival_month needs to be standardised.
 - checkout_day has negative floats
 - num_adults needs to be standardised.

I also want to take a closer look at the 5 date columns later on.

*/


-- ================================================================================
-- Nulls
-- ================================================================================

SELECT
    COUNT(*) - COUNT(booking_id) AS booking_id_nulls,
    COUNT(*) - COUNT(no_show) AS no_show_nulls,
    COUNT(*) - COUNT(branch) AS branch_nulls,
    COUNT(*) - COUNT(booking_month) AS booking_month_nulls,
    COUNT(*) - COUNT(arrival_month) AS arrival_month_nulls,
    COUNT(*) - COUNT(arrival_day) AS arrival_day_nulls,
    COUNT(*) - COUNT(checkout_month) AS checkout_month_nulls,
    COUNT(*) - COUNT(checkout_day) AS checkout_day_nulls,
    COUNT(*) - COUNT(country) AS country_nulls,
    COUNT(*) - COUNT(first_time) AS first_time_nulls,
    COUNT(*) - COUNT(room) AS room_nulls,
    COUNT(*) - COUNT(price) AS price_nulls,
    COUNT(*) - COUNT(platform) AS platform_nulls,
    COUNT(*) - COUNT(num_adults) AS num_adults_nulls,
    COUNT(*) - COUNT(num_children) AS num_children_nulls
FROM `project2610-511002`.noshow.staging;
-- There are 21613 nulls in room and 24882 nulls in price. All the other columns have 1 null each.

SELECT
    * 
FROM `project2610-511002`.noshow.staging 
WHERE room IS NULL 
    AND price IS NULL;
-- The nulls in room and price are exclusive. There is however 1 row of entirely nulls which is a straightforward delete.

SELECT
    ROUND(100.0 * (COUNT(*) - COUNT(room)) / COUNT(*), 2) AS room_nulls_pct,
    ROUND(100.0 * (COUNT(*) - COUNT(price)) / COUNT(*), 2) AS price_nulls_pct
FROM `project2610-511002`.noshow.staging;
-- 21k (18%) and 24k (20%) are too large in proportion, I'll consider some form of imputing.


CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging2 AS
SELECT * FROM `project2610-511002`.noshow.staging
WHERE room IS NOT NULL OR price IS NOT NULL;
-- 119391 -> 119390 rows

SELECT COUNT(*) FROM `project2610-511002`.noshow.staging2;


-- ================================================================================
-- Duplicates & double-bookings
-- ================================================================================

SELECT booking_id 
FROM `project2610-511002`.noshow.staging2 
GROUP BY 1 
HAVING COUNT(*) > 1;
-- No duplicate booking_ids


SELECT
    *,
    ROW_NUMBER() OVER (PARTITION BY booking_id, CAST(no_show AS STRING), branch, booking_month, arrival_month, CAST(arrival_day AS STRING), checkout_month, CAST(checkout_day AS STRING), country, first_time, room, price, platform, num_adults, CAST(num_children AS STRING)) AS rownum
FROM `project2610-511002`.noshow.staging2
QUALIFY rownum > 1;
-- No duplicate rows

-- --------------------------------------------------------------------------------

-- Given the context of hospitality & no-show bookings I wanted to check for double bookings. 
-- My theory is double bookings would show up when excluding specifically booking_id & no_show.

SELECT
    *,
    ROW_NUMBER() OVER (PARTITION BY branch, booking_month, arrival_month, CAST(arrival_day AS STRING), checkout_month, CAST(checkout_day AS STRING), country, first_time, room, price, platform, num_adults, CAST(num_children AS STRING)) AS rownum
FROM `project2610-511002`.noshow.staging2
QUALIFY rownum > 1;
-- This produced 897 rows.

WITH double_bookings AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY branch, booking_month, arrival_month, CAST(arrival_day AS STRING), checkout_month, CAST(checkout_day AS STRING), country, first_time, room, price, platform, num_adults, CAST(num_children AS STRING)) AS rownum
    FROM `project2610-511002`.noshow.staging2
    QUALIFY rownum > 1
)

SELECT COUNT(*)
FROM double_bookings 
WHERE price IS NULL;
-- Next I found the common factor was price was missing.
-- Given the high variability of price, these are unlikely to be true duplicates/double bookings.


-- ================================================================================
-- Data types & string manipulation
-- ================================================================================

-- no_show (change 1.0 & 0.0 to 1 & 0. float to integer)
SELECT 
    no_show, 
    COUNT(*)
FROM `project2610-511002`.noshow.staging2
GROUP BY 1;

-- arrival_day (also float to integer)
SELECT 
    arrival_day, 
    COUNT(*)
FROM `project2610-511002`.noshow.staging2
GROUP BY 1
ORDER BY 1;



-- checkout_day (typos: float to integer & remove negative sign)
SELECT
    checkout_day,
    COUNT(*)
FROM `project2610-511002`.noshow.staging2
GROUP BY 1
ORDER BY 1;

SELECT
    COUNT(*) AS checkout_day_cnt,
    COUNT(CASE WHEN checkout_day < 0 THEN 1 ELSE NULL END) AS num_negative_checkout_day,
    ROUND(100.0 * COUNT(CASE WHEN checkout_day < 0 THEN 1 ELSE NULL END) / COUNT(*), 2) AS negative_checkout_day_pct,
    COUNT(CASE WHEN checkout_day > 0 THEN 1 ELSE NULL END) AS num_positive_checkout_day,
    ROUND(100.0 * COUNT(CASE WHEN checkout_day > 0 THEN 1 ELSE NULL END) / COUNT(*), 2) AS positive_checkout_day_pct
FROM `project2610-511002`.noshow.staging2;
-- 5696 rows (4.77%) were negative which doesn't make sense for checkout_day.

-- I'll compare checkout_day descriptive stats against arrival_day. If these are straightforward typos they should not differ too much after cleaning.

-- --------------------------------------------------------------------------------

-- Creating a describe procedure (SQL doesn't have a describe fn like pandas to compare descriptive stats of multiple columns)
-- For input it expects the project name, dataset name, table name, & lastly an array for column name/s.
CREATE OR REPLACE PROCEDURE `project2610-511002`.noshow.describe_table(
  p_project_id STRING,
  p_dataset_id STRING,
  p_table_name STRING,
  p_columns ARRAY<STRING>
)
BEGIN

  DECLARE v_table STRING;
  DECLARE v_sql STRING;

  ASSERT REGEXP_CONTAINS(p_project_id, r'^[A-Za-z0-9-]+$')
    AS 'Invalid project ID';

  ASSERT REGEXP_CONTAINS(p_dataset_id, r'^[A-Za-z0-9_]+$')
    AS 'Invalid dataset ID';

  ASSERT REGEXP_CONTAINS(p_table_name, r'^[A-Za-z0-9_]+$')
    AS 'Invalid table name';

  ASSERT ARRAY_LENGTH(p_columns) > 0
    AS 'Please provide at least one column';

  ASSERT NOT EXISTS (
    SELECT 1
    FROM UNNEST(p_columns) AS col
    WHERE NOT REGEXP_CONTAINS(col, r'^[A-Za-z0-9_]+$')
  ) AS 'Invalid column name';

  SET v_table = FORMAT(
    '`%s.%s.%s`',
    p_project_id,
    p_dataset_id,
    p_table_name
  );

  SET v_sql = (
    SELECT STRING_AGG(
      FORMAT("""
        SELECT
          '%s' AS column_name,
          COUNT(value) AS count,
          AVG(value) AS mean,
          STDDEV(value) AS std,
          MIN(value) AS min,
          MAX(p25) AS percentile_25,
          MAX(p50) AS percentile_50,
          MAX(p75) AS percentile_75,
          MAX(value) AS max,
          MAX(p75) - MAX(p25) AS iqr,
          MAX(p25) - 1.5 * (MAX(p75) - MAX(p25)) AS lower_bound,
          MAX(p75) + 1.5 * (MAX(p75) - MAX(p25)) AS upper_bound
        FROM (
          SELECT
            SAFE_CAST(`%s` AS FLOAT64) AS value,

            PERCENTILE_DISC(
              SAFE_CAST(`%s` AS FLOAT64),
              0.25 IGNORE NULLS
            ) OVER() AS p25,

            PERCENTILE_DISC(
              SAFE_CAST(`%s` AS FLOAT64),
              0.50 IGNORE NULLS
            ) OVER() AS p50,

            PERCENTILE_DISC(
              SAFE_CAST(`%s` AS FLOAT64),
              0.75 IGNORE NULLS
            ) OVER() AS p75

          FROM %s
        )
      """,
      col, col, col, col, col, v_table
      ),
      ' UNION ALL '
    )
    FROM UNNEST(p_columns) AS col
  );

  EXECUTE IMMEDIATE v_sql;

END;

-- --------------------------------------------------------------------------------

-- checkout_day_clean column for before/after comparison
CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging2 AS 
SELECT
    *,
    CAST(ABS(checkout_day) AS INTEGER) AS checkout_day_clean
FROM `project2610-511002`.noshow.staging2;

CALL `project2610-511002`.noshow.describe_table(
  'project2610-511002',
  'noshow',
  'staging2',
  ['checkout_day', 'checkout_day_clean', 'arrival_day']
);
-- The assumption of typos was right. Checkout_day_clean mirrors arrival_day stats. 
-- Fixing 5k typos shifted the min from -31 to 1, and standard deviation from 11.063 to 8.775, closer to arrival_day standard deviation of 8.780.



-- num_children (also float to integer)
SELECT
    num_children,
    COUNT(*)
FROM `project2610-511002`.noshow.staging2
GROUP BY 1;

-- first_time (change true/false to 1's & 0's)
SELECT
    first_time,
    COUNT(*)
FROM `project2610-511002`.noshow.staging2
GROUP BY 1;



-- num_adults (standardize 'one', 'two', '1', '2' to 1 & 2. string to integer)
SELECT
    num_adults,
    COUNT(*)
FROM `project2610-511002`.noshow.staging2
GROUP BY 1;

WITH test_cte AS (
    SELECT
        num_adults,
        CASE
            WHEN num_adults = 'one' THEN 1
            WHEN num_adults = 'two' THEN 2
            ELSE CAST(num_adults AS INTEGER)
        END AS num_adults_clean
    FROM `project2610-511002`.noshow.staging2
)

SELECT
    num_adults_clean,
    COUNT(*)
FROM test_cte
GROUP BY 1;



-- price (reconcile 2 currencies, without changing nulls. string to float. round to 2.)
SELECT
    COUNT(CASE WHEN REGEXP_CONTAINS(price, 'SGD') THEN 1 ELSE NULL END) AS num_rows_sgd,
    COUNT(CASE WHEN REGEXP_CONTAINS(price, 'USD') THEN 1 ELSE NULL END) AS num_rows_usd,
    COUNT(CASE WHEN price IS NULL THEN 1 ELSE NULL END) AS num_rows_null
FROM `project2610-511002`.noshow.staging2;

SELECT
    price,
    CASE
        WHEN REGEXP_CONTAINS(price, 'SGD') THEN ROUND(CAST(SUBSTR(price, 6) AS FLOAT64), 2)
        WHEN REGEXP_CONTAINS(price, 'USD') THEN ROUND(CAST(SUBSTR(price, 6) AS FLOAT64) * 1.29, 2)
        ELSE NULL
    END AS price_cleaned
FROM `project2610-511002`.noshow.staging2;


-- --------------------------------------------------------------------------------

-- ALTER/UPDATE don't work for the above non-supported data type conversions, so I'll do them together in 1 CTAS command.

CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging3 AS
SELECT 
    booking_id, 
    CAST(no_show AS INTEGER) AS no_show, 
    branch, 
    booking_month, 
    arrival_month, 
    CAST(arrival_day AS INTEGER) AS arrival_day, 
    checkout_month, 
    CAST(ABS(checkout_day) AS INTEGER) AS checkout_day, 
    country, 
    CAST(first_time AS INTEGER) AS first_time, 
    room, 
    CASE
        WHEN REGEXP_CONTAINS(price, 'SGD') THEN ROUND(CAST(SUBSTR(price, 6) AS FLOAT64), 2)
        WHEN REGEXP_CONTAINS(price, 'USD') THEN ROUND(CAST(SUBSTR(price, 6) AS FLOAT64) * 1.29, 2)
        ELSE NULL
    END AS price,
    platform, 
    CASE
        WHEN num_adults = 'one' THEN 1
        WHEN num_adults = 'two' THEN 2
        ELSE CAST(num_adults AS INTEGER)
    END AS num_adults,
    CAST(num_children AS INTEGER) AS num_children
FROM `project2610-511002`.noshow.staging2;


-- --------------------------------------------------------------------------------

-- Checking staging table 3:


SELECT * FROM `project2610-511002`.noshow.staging3;

SELECT COUNT(*) FROM `project2610-511002`.noshow.staging3;

-- no_show (change 1.0 & 0.0 to 1 & 0. float to integer)
SELECT 
    no_show, 
    COUNT(*)
FROM `project2610-511002`.noshow.staging3
GROUP BY 1;

-- arrival_day (also float to integer)
SELECT 
    arrival_day, 
    COUNT(*)
FROM `project2610-511002`.noshow.staging3
GROUP BY 1
ORDER BY 1;

-- checkout_day (float to integer & remove negative sign)
SELECT
    checkout_day,
    COUNT(*)
FROM `project2610-511002`.noshow.staging3
GROUP BY 1
ORDER BY 1;

-- num_children (also float to integer)
SELECT
    num_children,
    COUNT(*)
FROM `project2610-511002`.noshow.staging3
GROUP BY 1;

-- first_time (change true/false to 1's & 0's)
SELECT
    first_time,
    COUNT(*)
FROM `project2610-511002`.noshow.staging3
GROUP BY 1;

-- num_adults (standardize 'one', 'two', '1', '2' to 1 & 2. string to integer)
SELECT
    num_adults,
    COUNT(*)
FROM  `project2610-511002`.noshow.staging3
GROUP BY 1;

-- price (reconcile 2 different currencies, without changing nulls. string to float. round)
SELECT
    COUNT(CASE WHEN price IS NULL THEN 1 ELSE NULL END) AS num_rows_null
FROM `project2610-511002`.noshow.staging3;
-- 24881 nulls left


-- Data types
SELECT column_name, data_type
FROM `project2610-511002.noshow.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'staging3';


-- --------------------------------------------------------------------------------


-- arrival_month (inconsistent capitalization. 88 distinct months where it should be 12)
SELECT
    arrival_month,
    COUNT(*)
FROM `project2610-511002`.noshow.staging3
GROUP BY 1;

UPDATE `project2610-511002`.noshow.staging3
SET arrival_month = INITCAP(arrival_month)
WHERE TRUE;

SELECT DISTINCT arrival_month 
FROM `project2610-511002`.noshow.staging3;



-- ================================================================================
-- Engineering num_people column
-- ================================================================================

-- It's more useful to track overall group-size versus differentiating adult/child.

ALTER TABLE `project2610-511002`.noshow.staging3
ADD COLUMN num_people INTEGER;

UPDATE `project2610-511002`.noshow.staging3
SET num_people = num_adults + num_children
WHERE TRUE;


-- Checks:

SELECT
    num_adults,
    num_children,
    num_people
FROM `project2610-511002`.noshow.staging3;


SELECT column_name, data_type
FROM `project2610-511002.noshow.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'staging3';


CALL `project2610-511002`.noshow.describe_table(
  'project2610-511002',
  'noshow',
  'staging3',
  ['num_adults', 'num_children', 'num_people']
);
-- Mean group size was 2.29, with a standard deviation of 0.95. Median was 2, min was 1, max was 5.



ALTER TABLE `project2610-511002`.noshow.staging3
DROP COLUMN num_adults;

ALTER TABLE `project2610-511002`.noshow.staging3
DROP COLUMN num_children;


-- ================================================================================
-- Engineering arrival_date, checkout_date, & length_of_stay 
-- ================================================================================


-- There are 5 date columns: booking_month, arrival_month, arrival_day, checkout_month, checkout_day.

-- booking_month isn't useful without year and day.
ALTER TABLE `project2610-511002`.noshow.staging3
DROP COLUMN booking_month;


-- Only year was missing for arrival and checkout data. If I assume these were bookings for a single calendar year I can get the full dates + length of stay.

-- Checking for a leap year.
SELECT
    *
FROM `project2610-511002`.noshow.staging3
WHERE (arrival_month = 'February' AND arrival_day = 29)
    OR (checkout_month = 'February' AND checkout_day = 29);
-- 96 records were arriving on 29-Feb. 

-- I'll use the latest leap year 2024

-- arrival_date
ALTER TABLE `project2610-511002`.noshow.staging3
ADD COLUMN arrival_date DATE;

UPDATE `project2610-511002`.noshow.staging3
SET arrival_date = SAFE_CAST(
    '2024-' ||
    CASE
        WHEN arrival_month = 'January' THEN '01-'
        WHEN arrival_month = 'February' THEN '02-'
        WHEN arrival_month = 'March' THEN '03-'
        WHEN arrival_month = 'April' THEN '04-'
        WHEN arrival_month = 'May' THEN '05-'
        WHEN arrival_month = 'June' THEN '06-'
        WHEN arrival_month = 'July' THEN '07-'
        WHEN arrival_month = 'August' THEN '08-'
        WHEN arrival_month = 'September' THEN '09-'
        WHEN arrival_month = 'October' THEN '10-'
        WHEN arrival_month = 'November' THEN '11-'
        WHEN arrival_month = 'December' THEN '12-'
    END ||
    CAST(arrival_day AS STRING) 
    AS DATE
)
WHERE TRUE;

-- checkout_date
ALTER TABLE `project2610-511002`.noshow.staging3
ADD COLUMN checkout_date DATE;

UPDATE `project2610-511002`.noshow.staging3
SET checkout_date = SAFE_CAST(
    '2024-' ||
    CASE
        WHEN checkout_month = 'January' THEN '01-'
        WHEN checkout_month = 'February' THEN '02-'
        WHEN checkout_month = 'March' THEN '03-'
        WHEN checkout_month = 'April' THEN '04-'
        WHEN checkout_month = 'May' THEN '05-'
        WHEN checkout_month = 'June' THEN '06-'
        WHEN checkout_month = 'July' THEN '07-'
        WHEN checkout_month = 'August' THEN '08-'
        WHEN checkout_month = 'September' THEN '09-'
        WHEN checkout_month = 'October' THEN '10-'
        WHEN checkout_month = 'November' THEN '11-'
        WHEN checkout_month = 'December' THEN '12-'
    END ||
    CAST(checkout_day AS STRING) 
    AS DATE
)
WHERE TRUE;

-- --------------------------------------------------------------------------------

-- Error checking:

SELECT * FROM `project2610-511002`.noshow.staging3;

SELECT 
    COUNT(CASE WHEN arrival_date IS NULL THEN 1 ELSE NULL END) AS arrival_date_errors,
    COUNT(CASE WHEN checkout_date IS NULL THEN 1 ELSE NULL END) AS checkout_date_errors,
    COUNT(CASE WHEN arrival_date > checkout_date THEN 1 ELSE NULL END) AS year_end_errors
FROM `project2610-511002`.noshow.staging3;
-- 792 rows have guests checking in after they check out. 

SELECT 
    DISTINCT arrival_month, checkout_month
FROM `project2610-511002`.noshow.staging3
WHERE arrival_date > checkout_date;
-- These are Dec-Jan pairs. 
-- I'll assume these are records checking out in 2024.

SELECT
    arrival_date,
    checkout_date,
    CASE
        WHEN arrival_date > checkout_date THEN DATE_ADD(arrival_date, INTERVAL -1 YEAR)
        ELSE arrival_date
    END AS arrival_date_cleaned
FROM `project2610-511002`.noshow.staging3
WHERE arrival_date > checkout_date;


UPDATE `project2610-511002`.noshow.staging3
SET arrival_date = DATE_ADD(arrival_date, INTERVAL -1 YEAR)
WHERE arrival_date > checkout_date;


SELECT * 
FROM `project2610-511002`.noshow.staging3
WHERE arrival_date > checkout_date;


-- --------------------------------------------------------------------------------

-- length_of_stay

SELECT
    arrival_date,
    checkout_date,
    DATE_DIFF(checkout_date, arrival_date, DAY) AS length_of_stay
FROM `project2610-511002`.noshow.staging3;


CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging4 AS
SELECT
    *,
    DATE_DIFF(checkout_date, arrival_date, DAY) AS length_of_stay
FROM `project2610-511002`.noshow.staging3;


-- Given my working assumption of what year it is, I won't be engineering more date-related features beyond this.


-- --------------------------------------------------------------------------------

-- Checks on the 3 new columns:


SELECT
    arrival_date, 
    checkout_date, 
    length_of_stay 
FROM `project2610-511002`.noshow.staging4;


SELECT column_name, data_type
FROM `project2610-511002.noshow.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'staging4';


CALL `project2610-511002`.noshow.describe_table(
  'project2610-511002',
  'noshow',
  'staging4',
  ['length_of_stay']
);
-- length_of_stay had a mean of 2.11, with a standard deviation of 2.17. 
-- Min & Q1 was 1. Median & Q3 was 2. Max was 64.
-- We see a wide range from 1-64 days, but the majority was 1-2 days.


-- min, q1, q2, q3, max of the new date columns
SELECT
    PERCENTILE_DISC(arrival_date, 0 IGNORE NULLS) OVER() AS arrival_date_min,
    PERCENTILE_DISC(arrival_date, 0.25 IGNORE NULLS) OVER() AS arrival_date_p25,
    PERCENTILE_DISC(arrival_date, 0.50 IGNORE NULLS) OVER() AS arrival_date_p50,
    PERCENTILE_DISC(arrival_date, 0.75 IGNORE NULLS) OVER() AS arrival_date_p75,
    PERCENTILE_DISC(arrival_date, 1 IGNORE NULLS) OVER() AS arrival_date_max,

    PERCENTILE_DISC(checkout_date, 0 IGNORE NULLS) OVER() AS checkout_date_min,
    PERCENTILE_DISC(checkout_date, 0.25 IGNORE NULLS) OVER() AS checkout_date_p25,
    PERCENTILE_DISC(checkout_date, 0.50 IGNORE NULLS) OVER() AS checkout_date_p50,
    PERCENTILE_DISC(checkout_date, 0.75 IGNORE NULLS) OVER() AS checkout_date_p75,
    PERCENTILE_DISC(checkout_date, 1 IGNORE NULLS) OVER() AS checkout_date_max
FROM `project2610-511002`.noshow.staging4
LIMIT 1;
-- arrival_date min was 2023-12-08. All bookings check out in 2024.


-- ================================================================================
-- Distribution, spread
-- ================================================================================


-- BigQuery has in-built visualization for bar charts & histograms. I'll export these visuals.


-- num_people
SELECT
    num_people,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1
ORDER BY 1;
-- There were comparatively much fewer bookings of 5 guests. Within expectations.


-- branch
SELECT
    branch,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;
-- The Changi branch had double the bookings of the Orchard branch.


-- no_show
SELECT
    no_show,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;


-- arrival_month
SELECT
    arrival_month,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;
-- Check ins peak in August with a low in January.


-- checkout_month
SELECT
    checkout_month,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;
-- Check outs peak in August with a low in December.


-- arrival_day
SELECT
    arrival_day,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1
ORDER BY 1;
-- Uniform distribution, but a much lower frequency for the 31st. As expected.


-- checkout_day
SELECT
    checkout_day,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1
ORDER BY 1;
-- Mirrors arrival_day.


-- country
SELECT
    country,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;
-- Most guests were from China & Indonesia.


-- first_time
SELECT
    first_time,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;
-- Almost all guests were first timers.


-- room
SELECT
    room,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;
-- King rooms were very popular. Only 761 President suite bookings, expected of a premium offering.


-- platform
SELECT
    platform,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1;
-- Online methods of booking were more popular (website, email), versus phone & agent.



-- price (bin width $250)
SELECT
    FLOOR(price / 250) * 250 AS price_250,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
WHERE price IS NOT NULL
GROUP BY 1
ORDER BY 1;
-- prices were heavily concentrated in the $750-$1k bin.

-- length_of_stay (bin width 5days)
SELECT
    FLOOR(length_of_stay / 5) * 5 AS length_of_stay_5,
    COUNT(*) AS frequency
FROM `project2610-511002`.noshow.staging4
GROUP BY 1
ORDER BY 1;
-- length of stay was heavily concentrated in the 0-5day bin.

-- By isolation, position, and size: price (after $1.5k) and length_of_stay (after 15 days) may have outliers.



CALL `project2610-511002`.noshow.describe_table(
  'project2610-511002',
  'noshow',
  'staging4',
  ['price', 'length_of_stay']
);
-- Referring to the max, prices around $2k and stays around 60 days are more than a few standard deviations from the mean.
-- They exceed the IQR upper bound of $1289 and 3.5 days. I'll focus on checking them for outliers.


-- ================================================================================
-- Outliers
-- ================================================================================


-- Creating an identify outliers procedure:

-- For input it expects the project name, dataset name, table name, an array for column name/s, and lastly a grouping column to check for outliers within groups/partitions instead of the entire dataset. The grouping column is optional and accepts a NULL entry.

-- It outputs a table with all identified outliers, adding columns identifying: the outlier column name, the outlier column value, q1, q3, iqr, the lower bound, the upper bound, outlier type, the grouping/partition value (NULL if no grouping column chosen).

CREATE OR REPLACE PROCEDURE
  `project2610-511002`.noshow.identify_outliers(
    p_project_id STRING,
    p_dataset_id STRING,
    p_table_name STRING,
    p_columns ARRAY<STRING>,
    p_group_column STRING
  )

BEGIN

  DECLARE v_table STRING;
  DECLARE v_sql STRING;
  DECLARE v_partition STRING;
  DECLARE v_group_value STRING;

  ASSERT REGEXP_CONTAINS(p_project_id, r'^[A-Za-z0-9-]+$')
    AS 'Invalid project ID';

  ASSERT REGEXP_CONTAINS(p_dataset_id, r'^[A-Za-z0-9_]+$')
    AS 'Invalid dataset ID';

  ASSERT REGEXP_CONTAINS(p_table_name, r'^[A-Za-z0-9_]+$')
    AS 'Invalid table name';

  ASSERT ARRAY_LENGTH(p_columns) > 0
    AS 'Please provide at least one column';

  ASSERT NOT EXISTS (
    SELECT 1
    FROM UNNEST(p_columns) AS col
    WHERE NOT IFNULL(
      REGEXP_CONTAINS(col, r'^[A-Za-z0-9_]+$'),
      FALSE
    )
  ) AS 'Invalid column name';

  ASSERT p_group_column IS NULL
    OR REGEXP_CONTAINS(
      p_group_column, r'^[A-Za-z0-9_]+$'
    )
    AS 'Invalid grouping column';

  SET v_table = FORMAT(
    '`%s.%s.%s`',
    p_project_id,
    p_dataset_id,
    p_table_name
  );

  IF p_group_column IS NOT NULL THEN

    SET v_partition = FORMAT(
      'PARTITION BY t.`%s`',
      p_group_column
    );

    SET v_group_value = FORMAT(
      'TO_JSON_STRING(t.`%s`)',
      p_group_column
    );

  ELSE

    SET v_partition = '';
    SET v_group_value = 'CAST(NULL AS STRING)';

  END IF;

  SET v_sql = (
    SELECT STRING_AGG(
      FORMAT("""
        SELECT
          t.*,

          '%s' AS outlier_column,

          SAFE_CAST(t.`%s` AS FLOAT64)
            AS outlier_value,

          q3 - q1 AS iqr,

          q1 - 1.5 * (q3 - q1)
            AS lower_bound,

          q3 + 1.5 * (q3 - q1)
            AS upper_bound,

          CASE
            WHEN SAFE_CAST(t.`%s` AS FLOAT64)
              < q1 - 1.5 * (q3 - q1)
              THEN 'LOW'

            WHEN SAFE_CAST(t.`%s` AS FLOAT64)
              > q3 + 1.5 * (q3 - q1)
              THEN 'HIGH'
          END AS outlier_type,

          %s AS group_value

        FROM (

          SELECT
            t.*,

            PERCENTILE_CONT(
              SAFE_CAST(t.`%s` AS FLOAT64),
              0.25 IGNORE NULLS
            ) OVER (%s) AS q1,

            PERCENTILE_CONT(
              SAFE_CAST(t.`%s` AS FLOAT64),
              0.75 IGNORE NULLS
            ) OVER (%s) AS q3

          FROM %s AS t

        ) AS t

        WHERE
          SAFE_CAST(t.`%s` AS FLOAT64)
            < q1 - 1.5 * (q3 - q1)

          OR

          SAFE_CAST(t.`%s` AS FLOAT64)
            > q3 + 1.5 * (q3 - q1)

      """,
        col,
        col,
        col,
        col,
        v_group_value,
        col,
        v_partition,
        col,
        v_partition,
        v_table,
        col,
        col
      ),
      ' UNION ALL '
    )
    FROM (
      SELECT DISTINCT col
      FROM UNNEST(p_columns) AS col
    )
  );

  EXECUTE IMMEDIATE
    'CREATE OR REPLACE TABLE `project2610-511002`.noshow.outlier_results AS '
    || v_sql;

END;

-- --------------------------------------------------------------------------------


-- Price first:


CALL `project2610-511002`.noshow.identify_outliers(
  'project2610-511002',
  'noshow',
  'staging4',
  ['price'],
  NULL
);

SELECT *
FROM `project2610-511002`.noshow.outlier_results;
-- Price has a lot of outliers 16786.


-- Room type typically has a strong relationship with price. Let me check.
WITH median_col AS (
    SELECT
        *,
        PERCENTILE_DISC(price, 0.5 IGNORE NULLS) OVER (PARTITION BY room) AS median_price
    FROM `project2610-511002`.noshow.staging4
)

SELECT
    room,
    COUNT(*) AS booking_count,
    ROUND(AVG(price), 2) AS mean_price,
    MAX(median_price) AS median_price,
    MIN(price) AS min_price,
    MAX(price) AS max_price,
    ROUND(MAX(price) - MIN(price), 2) AS price_range
FROM median_col
WHERE price IS NOT NULL 
    AND room IS NOT NULL
GROUP BY 1
ORDER BY 3 DESC;
-- Mean price is closely related to room type: President suite is highest, then king, queen, single.
-- Mean and median prices don't diverge (except for queen having a slightly higher median price than king).
-- President Suite has the highest price range of $956.47.

-- Removing 16k+ data points would mean losing the bulk of president suite & single rooms (~14% of all records).


-- Now slicing by room.
CALL `project2610-511002`.noshow.identify_outliers(
  'project2610-511002',
  'noshow',
  'staging4',
  ['price'],
  'room'
);

SELECT *
FROM `project2610-511002`.noshow.outlier_results
WHERE room IS NOT NULL;
-- 11 outliers in price. All President Suite, all lower bound.

-- This makes sense. 
-- President Suite has the highest price range. Expected of our premium/priciest option. 
-- Guests being sensitive to price will tend to monitor prices & book when low.

-- These are not true outliers.


-- --------------------------------------------------------------------------------


-- length_of_stay:


CALL `project2610-511002`.noshow.identify_outliers(
  'project2610-511002',
  'noshow',
  'staging4',
  ['length_of_stay'],
  NULL
);

SELECT *
FROM `project2610-511002`.noshow.outlier_results
WHERE outlier_type = 'HIGH';
-- 8783 outliers (~7.4% of all data points). All upper bound (More than 3.5 days)


-- Binning length_of_stay into weeks.
SELECT
    CASE
        WHEN length_of_stay <= 7 THEN '1 week'
        WHEN length_of_stay <= 14 THEN '2 week'
        WHEN length_of_stay <= 21 THEN '3 week'
        WHEN length_of_stay <= 28 THEN '4 week'
        WHEN length_of_stay <= 35 THEN '5 week'
        WHEN length_of_stay <= 42 THEN '6 week'
        WHEN length_of_stay <= 49 THEN '7 week'
        WHEN length_of_stay <= 56 THEN '8 week'
        WHEN length_of_stay <= 64 THEN '9 week'
    END AS length_of_stay_binned,
    COUNT(*) AS booking_count,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS booking_count_pct
FROM `project2610-511002`.noshow.staging4
GROUP BY 1
ORDER BY 1;
-- Bookings drop sharply as stay length increases. 97.1% of all bookings were within 1 week. 


-- The vast majority of bookings were for a few days.
-- Bookings with long length_of_stay are rare but not erroneous.


-- ================================================================================
-- Imputing nulls
-- ================================================================================

-- Checking again, including new columns
SELECT
    COUNT(*) - COUNT(booking_id) AS booking_id_nulls,
    COUNT(*) - COUNT(no_show) AS no_show_nulls,
    COUNT(*) - COUNT(branch) AS branch_nulls,
    COUNT(*) - COUNT(arrival_month) AS arrival_month_nulls,
    COUNT(*) - COUNT(arrival_day) AS arrival_day_nulls,
    COUNT(*) - COUNT(checkout_month) AS checkout_month_nulls,
    COUNT(*) - COUNT(checkout_day) AS checkout_day_nulls,
    COUNT(*) - COUNT(country) AS country_nulls,
    COUNT(*) - COUNT(first_time) AS first_time_nulls,
    COUNT(*) - COUNT(room) AS room_nulls,
    COUNT(*) - COUNT(price) AS price_nulls,
    COUNT(*) - COUNT(platform) AS platform_nulls,
    COUNT(*) - COUNT(num_people) AS num_people_nulls,
    COUNT(*) - COUNT(arrival_date) AS arrival_date_nulls,
    COUNT(*) - COUNT(checkout_date) AS checkout_date_nulls,
    COUNT(*) - COUNT(length_of_stay) AS length_of_stay_nulls
FROM `project2610-511002`.noshow.staging4;

SELECT *
FROM `project2610-511002`.noshow.staging4
WHERE room IS NULL
    AND price IS NULL;
-- 21612 (18.1%) nulls in room, 24881 (20.8&) nulls in price, exclusive.

-- --------------------------------------------------------------------------------


-- Imputing price nulls 


SELECT
    room,
    price,
    CASE
        WHEN (room = 'President Suite' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'President Suite')
        WHEN (room = 'King' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'King')
        WHEN (room = 'Queen' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'Queen')
        WHEN (room = 'Single' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'Single')
        ELSE price
    END AS price_cleaned
FROM `project2610-511002`.noshow.staging4;
-- Using mean room price as median price for queen diverged.


CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging5 AS
SELECT
    booking_id,
    no_show,
    branch,
    arrival_month,
    arrival_day,
    checkout_month,
    checkout_day,
    country,
    first_time,
    room,
    CASE
        WHEN (room = 'President Suite' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'President Suite')
        WHEN (room = 'King' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'King')
        WHEN (room = 'Queen' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'Queen')
        WHEN (room = 'Single' AND price IS NULL) THEN (SELECT ROUND(AVG(price), 2) FROM `project2610-511002`.noshow.staging4 WHERE room = 'Single')
        ELSE price
    END AS price,
    platform,
    num_people,
    arrival_date,
    checkout_date,
    length_of_stay,
    CASE
        WHEN price IS NULL THEN 1
        ELSE 0
    END AS price_was_imputed,
    CASE
        WHEN room IS NULL THEN 1
        ELSE 0
    END AS room_was_imputed
FROM `project2610-511002`.noshow.staging4;


-- Checks
SELECT COUNT(*) - COUNT(price) AS price_nulls 
FROM `project2610-511002`.noshow.staging5;

SELECT column_name, data_type
FROM `project2610-511002.noshow.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'staging5';

SELECT 
    SUM(price_was_imputed) AS price_was_imputed_count,
    SUM(room_was_imputed) AS room_was_imputed_count
FROM `project2610-511002`.noshow.staging5;


-- --------------------------------------------------------------------------------


-- Imputing room nulls 


-- Checking breakdown of categories in room
SELECT
    room,
    COUNT(*) AS booking_count,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS booking_count_pct
FROM `project2610-511002`.noshow.staging5
WHERE room IS NOT NULL
GROUP BY 1;
-- Class imbalance. King: 70496/72.1%, Single: 15697/16.05%, Queen: 10824/11.07%, President Suite: 761/0.78%.


-- I'll train a boosted tree classifier model for predictive imputing with a custom 80/20 stratified split of training/validation data.


-- Split
CREATE OR REPLACE TABLE `project2610-511002`.noshow.room_model_split AS
WITH ranked AS (
    SELECT
        booking_id,

        room,

        branch,
        arrival_month,
        checkout_month,
        country,
        first_time,
        price,
        platform,
        num_people,
        length_of_stay,
        price_was_imputed,

        ROW_NUMBER() OVER (
            PARTITION BY room
            ORDER BY FARM_FINGERPRINT(CAST(booking_id AS STRING))
        ) AS row_num,

        COUNT(*) OVER (
            PARTITION BY room
        ) AS class_count

    FROM `project2610-511002`.noshow.staging5
    WHERE room IS NOT NULL
)

SELECT
    *,
    row_num <= CEIL(class_count * 0.20) AS is_validation
FROM ranked;


SELECT
    room,
    is_validation,
    COUNT(*) AS total
FROM `project2610-511002`.noshow.room_model_split
GROUP BY 1,2
ORDER BY 1,2;
-- President Suite is split 608 to 153


-- Train
CREATE OR REPLACE MODEL `project2610-511002`.noshow.room_classifier
OPTIONS (
    MODEL_TYPE = 'BOOSTED_TREE_CLASSIFIER',

    INPUT_LABEL_COLS = ['room'],

    DATA_SPLIT_METHOD = 'CUSTOM',
    DATA_SPLIT_COL = 'is_validation',

    AUTO_CLASS_WEIGHTS = TRUE,

    MAX_ITERATIONS = 50,
    EARLY_STOP = TRUE
)

AS

SELECT
    room,

    branch,
    arrival_month,
    checkout_month,
    country,
    first_time,
    price,
    platform,
    num_people,
    length_of_stay,
    price_was_imputed,

    is_validation
FROM `project2610-511002`.noshow.room_model_split;


-- Evaluate
SELECT *
FROM ML.EVALUATE(
    MODEL `project2610-511002`.noshow.room_classifier
);
-- Precision 94.8%, Recall 97.3%, Accuracy 97.1%, F1-score 95.9%, Log loss 5.8%, ROC AUC 99.9%

-- Confusion matrix
SELECT *
FROM ML.CONFUSION_MATRIX(
    MODEL `project2610-511002`.noshow.room_classifier
);
-- President Suite was well predicted with 152 of 153.


-- Refit with all 97778 labelled records
CREATE OR REPLACE MODEL `project2610-511002`.noshow.room_classifier
OPTIONS (
    MODEL_TYPE = 'BOOSTED_TREE_CLASSIFIER',

    INPUT_LABEL_COLS = ['room'],

    DATA_SPLIT_METHOD = 'NO_SPLIT',

    AUTO_CLASS_WEIGHTS = TRUE,

    MAX_ITERATIONS = 50
)

AS

SELECT
    room,

    branch,
    arrival_month,
    checkout_month,
    country,
    first_time,
    price,
    platform,
    num_people,
    length_of_stay,
    price_was_imputed

FROM `project2610-511002`.noshow.staging5
WHERE room IS NOT NULL;


-- Predict 21612 missing room values
CREATE OR REPLACE TABLE `project2610-511002`.noshow.room_predictions AS

SELECT
    booking_id,
    predicted_room,
    predicted_room_probs

FROM ML.PREDICT(
    MODEL `project2610-511002`.noshow.room_classifier,

  (
    SELECT
        booking_id,
        branch,
        arrival_month,
        checkout_month,
        country,
        first_time,
        price,
        platform,
        num_people,
        length_of_stay,
        price_was_imputed
    FROM `project2610-511002`.noshow.staging5
    WHERE room IS NULL
  )
);


-- Prediction confidence
SELECT
    predicted_room,
    COUNT(*) AS predicted_count,
    AVG(
    (
        SELECT MAX(prob)
        FROM UNNEST(predicted_room_probs)
    )
    ) AS avg_confidence
FROM `project2610-511002`.noshow.room_predictions
GROUP BY 1
ORDER BY 2 DESC;

-- Least confident predictions
SELECT
    booking_id,
    predicted_room,
    predicted_room_probs
FROM `project2610-511002`.noshow.room_predictions
ORDER BY (
    SELECT MAX(prob)
    FROM UNNEST(predicted_room_probs)
) ASC
LIMIT 100;
-- It looks like the model struggles slightly with differentiating Queen, they had an avg confidence of 0.89.


-- Merge predictions
CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging6 AS
SELECT
    a.booking_id,
    a.no_show,
    a.branch,
    a.arrival_month,
    a.arrival_day,
    a.checkout_month,
    a.checkout_day,
    a.country,
    a.first_time,
    COALESCE(a.room, p.predicted_room) AS room,
    a.price,
    a.platform,
    a.num_people,
    a.arrival_date,
    a.checkout_date,
    a.length_of_stay,
    a.price_was_imputed,
    a.room_was_imputed
FROM `project2610-511002`.noshow.staging5 a
LEFT JOIN `project2610-511002`.noshow.room_predictions p
    USING (booking_id);



SELECT COUNT(*) - COUNT(room) AS room_nulls 
FROM `project2610-511002`.noshow.staging6;


-- ================================================================================
-- Engineering revenue column
-- ================================================================================


-- With outliers and nulls handled I can derive revenue.

SELECT
    price,
    length_of_stay,
    ROUND(price * length_of_stay, 2) AS revenue
FROM `project2610-511002`.noshow.staging6;


CREATE OR REPLACE TABLE `project2610-511002`.noshow.staging7 AS
SELECT
    *,
    ROUND(price * length_of_stay, 2) AS revenue
FROM `project2610-511002`.noshow.staging6;


-- Checks
SELECT column_name, data_type
FROM `project2610-511002.noshow.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'staging7';
-- 19 columns, data types correct.




