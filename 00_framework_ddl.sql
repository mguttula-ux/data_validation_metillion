-- =============================================================================
-- SILVER LOAD FRAMEWORK — SNOWFLAKE DDL
-- Run once during environment setup (pre-first-load)
-- =============================================================================

-- ─── SCHEMAS ──────────────────────────────────────────────────────────────────
CREATE SCHEMA IF NOT EXISTS TEST_DB.TEST_SILVER;
CREATE SCHEMA IF NOT EXISTS TEST_DB.TEST_QUARANTINE;
CREATE SCHEMA IF NOT EXISTS TEST_DB.TEST_META;

-- =============================================================================
-- META TABLES
-- =============================================================================

-- ─── AUDIT TABLE ──────────────────────────────────────────────────────────────
-- Captures one record per pipeline run with full lifecycle metadata.
-- Satisfies AC: "audit record captures run_id, source, start/end time,
--               rows read/inserted/updated/rejected, and final status"
-- =============================================================================
CREATE TABLE IF NOT EXISTS TEST_DB.TEST_META.LOAD_AUDIT (
    RUN_ID            TEXT          NOT NULL,          -- UUID generated at run start
    DOMAIN_NAME       TEXT          NOT NULL,          -- 'CREDIT_CUSTOMERS', 'PREQUAL', etc.
    SOURCE_TABLE      TEXT          NOT NULL,          -- fully-qualified STG table
    TARGET_TABLE      TEXT          NOT NULL,          -- fully-qualified Silver table
    STATUS            TEXT          NOT NULL,          -- RUNNING | SUCCESS | FAILED
    ROWS_READ         INTEGER       DEFAULT 0,
    ROWS_INSERTED     INTEGER       DEFAULT 0,
    ROWS_UPDATED      INTEGER       DEFAULT 0,
    ROWS_REJECTED     INTEGER       DEFAULT 0,
    START_TIME        TIMESTAMP_NTZ NOT NULL,
    END_TIME          TIMESTAMP_NTZ,
    ERROR_MESSAGE     TEXT,
    PRIMARY KEY (RUN_ID)
);

-- ─── CHECKPOINT TABLE ─────────────────────────────────────────────────────────
-- Controls incremental loads. HIGH_WATER_MARK is only advanced on SUCCESS.
-- Satisfies AC: "processes only records after the last successful checkpoint"
--               "checkpoint is left unchanged" on failure
-- =============================================================================
CREATE TABLE IF NOT EXISTS TEST_DB.TEST_META.LOAD_CHECKPOINT (
    DOMAIN_NAME             TEXT          NOT NULL,    -- matches LOAD_AUDIT.DOMAIN_NAME
    LAST_SUCCESSFUL_RUN_TS  TIMESTAMP_NTZ,             -- wall-clock of last good run
    LAST_RUN_ID             TEXT,                      -- RUN_ID of last good run
    HIGH_WATER_MARK         TEXT,                      -- last MODIFIED_TIMESTAMP processed
    PRIMARY KEY (DOMAIN_NAME)
);

-- Seed initial checkpoint for CREDIT_CUSTOMERS domain.
-- Default high-water mark of epoch ensures first run reads all historical data.
INSERT INTO TEST_DB.TEST_META.LOAD_CHECKPOINT
    (DOMAIN_NAME, LAST_SUCCESSFUL_RUN_TS, HIGH_WATER_MARK)
VALUES
    ('CREDIT_CUSTOMERS', '1900-01-01 00:00:00', '1900-01-01 00:00:00')
ON CONFLICT (DOMAIN_NAME) DO NOTHING;

-- Seed for PreQual when onboarded (zero code change — just add a row):
-- INSERT INTO TEST_DB.TEST_META.LOAD_CHECKPOINT (DOMAIN_NAME, LAST_SUCCESSFUL_RUN_TS, HIGH_WATER_MARK)
-- VALUES ('PREQUAL', '1900-01-01 00:00:00', '1900-01-01 00:00:00')
-- ON CONFLICT (DOMAIN_NAME) DO NOTHING;

-- =============================================================================
-- STG TABLE — Add MODIFIED_TIMESTAMP if it does not already exist
-- =============================================================================
-- NOTE: If TEST_DB.TEST_RAW.CREDIT_CUSTOMERS already has a MODIFIED_TIMESTAMP
-- column, skip this block. Otherwise add it:

-- ALTER TABLE TEST_DB.TEST_RAW.CREDIT_CUSTOMERS
--     ADD COLUMN IF NOT EXISTS MODIFIED_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP();

-- =============================================================================
-- SILVER TABLE
-- =============================================================================
-- Clean, conformed records. MERGE target — idempotent on CLIENTNUM.
-- Satisfies AC: "idempotent restart produces no duplicate or missing rows"
-- =============================================================================
CREATE TABLE IF NOT EXISTS TEST_DB.TEST_SILVER.CREDIT_CUSTOMERS (
    CLIENTNUM                                                               TEXT          NOT NULL,
    CUSTOMER_AGE                                                            INTEGER,
    GENDER                                                                  TEXT,
    ATTRITION_FLAG                                                          TEXT,
    DEPENDENT_COUNT                                                         INTEGER,
    EDUCATION_LEVEL                                                         TEXT,
    MARITAL_STATUS                                                          TEXT,
    INCOME_CATEGORY                                                         TEXT,
    CARD_CATEGORY                                                           TEXT,
    MONTHS_ON_BOOK                                                          INTEGER,
    TOTAL_RELATIONSHIP_COUNT                                                INTEGER,
    MONTHS_INACTIVE_12_MON                                                  INTEGER,
    CONTACTS_COUNT_12_MON                                                   INTEGER,
    CREDIT_LIMIT                                                            NUMBER(18,2),
    TOTAL_REVOLVING_BAL                                                     NUMBER(18,2),
    AVG_OPEN_TO_BUY                                                         NUMBER(18,2),
    TOTAL_AMT_CHNG_Q4_Q1                                                    NUMBER(18,4),
    TOTAL_TRANS_AMT                                                         NUMBER(18,2),
    TOTAL_TRANS_CT                                                          INTEGER,
    TOTAL_CT_CHNG_Q4_Q1                                                     NUMBER(18,4),
    AVG_UTILIZATION_RATIO                                                   NUMBER(18,4),
    NAIVE_BAYES_CLASSIFIER_ATTRITION_FLAG_CARD_CATEGORY_CONTACTS_COUNT_12_MON_DEPENDENT_COUNT_EDUCATION_LEVEL_MONTHS_INACTIVE_12_MON_1   NUMBER(18,6),
    NAIVE_BAYES_CLASSIFIER_ATTRITION_FLAG_CARD_CATEGORY_CONTACTS_COUNT_12_MON_DEPENDENT_COUNT_EDUCATION_LEVEL_MONTHS_INACTIVE_12_MON_2   NUMBER(18,6),
    -- Framework lineage columns
    _RUN_ID                                                                 TEXT,
    _LOAD_TIMESTAMP                                                         TIMESTAMP_NTZ  DEFAULT CURRENT_TIMESTAMP(),
    PRIMARY KEY (CLIENTNUM)
);

-- =============================================================================
-- QUARANTINE TABLE
-- =============================================================================
-- Rejected / malformed records stored with their reason and run context.
-- Satisfies AC: "routed to an error/quarantine area with a reason,
--               without aborting the whole run"
-- =============================================================================
CREATE TABLE IF NOT EXISTS TEST_DB.TEST_QUARANTINE.CREDIT_CUSTOMERS_QUARANTINE (
    -- Lineage
    RUN_ID                                                                  TEXT,
    REJECTION_REASON                                                        TEXT,          -- 'NULL_PK', 'INVALID_GENDER', 'INVALID_AGE', 'DUPLICATE_PK', combinations
    QUARANTINE_TS                                                           TIMESTAMP_NTZ  DEFAULT CURRENT_TIMESTAMP(),
    -- All source columns preserved for reprocessing
    CLIENTNUM                                                               TEXT,
    CUSTOMER_AGE                                                            INTEGER,
    GENDER                                                                  TEXT,
    ATTRITION_FLAG                                                          TEXT,
    DEPENDENT_COUNT                                                         INTEGER,
    EDUCATION_LEVEL                                                         TEXT,
    MARITAL_STATUS                                                          TEXT,
    INCOME_CATEGORY                                                         TEXT,
    CARD_CATEGORY                                                           TEXT,
    MONTHS_ON_BOOK                                                          INTEGER,
    TOTAL_RELATIONSHIP_COUNT                                                INTEGER,
    MONTHS_INACTIVE_12_MON                                                  INTEGER,
    CONTACTS_COUNT_12_MON                                                   INTEGER,
    CREDIT_LIMIT                                                            NUMBER(18,2),
    TOTAL_REVOLVING_BAL                                                     NUMBER(18,2),
    AVG_OPEN_TO_BUY                                                         NUMBER(18,2),
    TOTAL_AMT_CHNG_Q4_Q1                                                    NUMBER(18,4),
    TOTAL_TRANS_AMT                                                         NUMBER(18,2),
    TOTAL_TRANS_CT                                                          INTEGER,
    TOTAL_CT_CHNG_Q4_Q1                                                     NUMBER(18,4),
    AVG_UTILIZATION_RATIO                                                   NUMBER(18,4),
    NAIVE_BAYES_CLASSIFIER_ATTRITION_FLAG_CARD_CATEGORY_CONTACTS_COUNT_12_MON_DEPENDENT_COUNT_EDUCATION_LEVEL_MONTHS_INACTIVE_12_MON_1   NUMBER(18,6),
    NAIVE_BAYES_CLASSIFIER_ATTRITION_FLAG_CARD_CATEGORY_CONTACTS_COUNT_12_MON_DEPENDENT_COUNT_EDUCATION_LEVEL_MONTHS_INACTIVE_12_MON_2   NUMBER(18,6)
);

-- =============================================================================
-- OPTIONAL: Quarantine summary view (thin read layer for business ops team)
-- =============================================================================
CREATE OR REPLACE VIEW TEST_DB.TEST_QUARANTINE.VW_QUARANTINE_SUMMARY AS
SELECT
    REJECTION_REASON,
    COUNT(*)        AS RECORD_COUNT,
    MAX(RUN_ID)     AS LATEST_RUN_ID,
    MAX(QUARANTINE_TS) AS LATEST_QUARANTINE_TS
FROM TEST_DB.TEST_QUARANTINE.CREDIT_CUSTOMERS_QUARANTINE
GROUP BY REJECTION_REASON
ORDER BY RECORD_COUNT DESC;

-- =============================================================================
-- DoD VERIFICATION QUERIES (run after test scenarios)
-- =============================================================================

-- 1. Audit log — check all runs
-- SELECT RUN_ID, DOMAIN_NAME, STATUS, ROWS_READ, ROWS_INSERTED, ROWS_UPDATED, ROWS_REJECTED, START_TIME, END_TIME
-- FROM TEST_DB.TEST_META.LOAD_AUDIT
-- ORDER BY START_TIME DESC;

-- 2. Silver row count
-- SELECT COUNT(*) AS SILVER_COUNT FROM TEST_DB.TEST_SILVER.CREDIT_CUSTOMERS;

-- 3. Quarantine breakdown
-- SELECT REJECTION_REASON, COUNT(*) FROM TEST_DB.TEST_QUARANTINE.CREDIT_CUSTOMERS_QUARANTINE GROUP BY 1;

-- 4. Checkpoint state (confirm advanced on SUCCESS, frozen on FAILED)
-- SELECT * FROM TEST_DB.TEST_META.LOAD_CHECKPOINT WHERE DOMAIN_NAME = 'CREDIT_CUSTOMERS';
