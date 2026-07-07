# dbt SCD Implementation Guide

## Overview
This document explains how dbt models implement Slowly Changing Dimensions (SCD) types as specified in the SSIS ETL project requirements.

---

## Model Strategy by SCD Type

### 1. DimDate - SCD Type 0 (Static)
**Materialization:** `table`
**Description:** Pre-populated reference table that never changes

**Characteristics:**
- Populated once during initial setup (covering 2000-2030)
- No updates ever applied
- All columns are fixed (SCD Type 0)
- Standard data warehouse calendar dimension

**dbt Implementation:**
```yaml
materialized = "table"
alias = "dim_date"
```

**Use Case:**
- Time-based filtering and aggregations
- Date arithmetic and calendar analysis
- Direct join key: `DateSK` (integer in YYYYMMDD format)

---

### 2. DimAtmBranch - SCD Type 1 (Overwrite)
**Materialization:** `table`
**Description:** Current state only; no history tracking

**Characteristics:**
- `BranchID`, `BranchName`, `BranchLocation` are Type 1
- When ATM relocates or branch name changes, old value is overwritten
- No `StartDate`/`EndDate` columns
- Most recent values only

**dbt Implementation:**
```yaml
materialized = "table"
alias = "dim_atm_branch"
indexes = [
  {"columns": ["AtmBk"], "unique": false}
]
```

**Change Handling:**
- New ATM → INSERT
- ATM location changes → UPDATE existing row
- No historical record kept

**SQL Pattern:**
```sql
-- Merge-style operation (handled at ETL load time)
-- dbt table materialization auto-replaces on every run
```

---

### 3. DimTransaction - SCD Type 2 (History)
**Materialization:** `incremental`
**Description:** Tracks all versions of transaction types over time

**Characteristics:**
- `TransactionTypeID` (surrogate PK, generated)
- `TransactionBK` (business key from source)
- `TransactionType` is tracked with history
- `StartDate`, `EndDate`, `IsCurrent` flags

**dbt Implementation:**
```yaml
materialized = "incremental"
alias = "dim_transaction"
unique_key = "TransactionBK"
```

**Change Handling:**
First Run (Full Refresh):
```
NEW transaction type → INSERT with StartDate=TODAY, EndDate=NULL, IsCurrent=1
```

Subsequent Runs (Incremental):
```
NEW transaction type → INSERT with StartDate=TODAY, EndDate=NULL, IsCurrent=1
EXISTING type UNCHANGED → Skip (no-op)
EXISTING type CHANGED → Expire old: UPDATE EndDate=TODAY-1, IsCurrent=0
                      → Insert new: INSERT with StartDate=TODAY, EndDate=NULL, IsCurrent=1
```

**Historical Query:**
```sql
-- Get current transaction type
SELECT * FROM dim_transaction WHERE IsCurrent = 1

-- Get all versions as of specific date
SELECT * FROM dim_transaction 
WHERE DATE >= StartDate AND (EndDate IS NULL OR DATE <= EndDate)
```

---

### 4. DimAccountCustomer - SCD Mixed (Type 0, 1, 2)
**Materialization:** `incremental`
**Description:** Complex dimension with three different SCD strategies

**Column Classification:**

| Column | SCD Type | Behavior |
|--------|----------|----------|
| gender | Type 0 | Fixed at insert, never changes |
| DB (DOB) | Type 0 | Fixed at insert, immutable |
| age | Type 1 | Always overwrite with current value |
| Balance | Type 1 | Always overwrite |
| CardStatus | Type 1 | Always overwrite |
| CardType | Type 1 | Always overwrite |
| CardNumber | Type 1 | Always overwrite |
| ExpiryDate | Type 1 | Always overwrite |
| AccountType | Type 1 | Always overwrite |
| state (address) | Type 2 | Track history (customer relocates) |
| AccountStatus | Type 2 | Track history (account suspended/reactivated) |

**dbt Implementation:**
```yaml
materialized = "incremental"
alias = "customer_account"
unique_key = ["Customer_BK", "Accountnumber"]
```

**Change Handling:**

**First Run (Full Refresh):**
```sql
INSERT INTO customer_account (
  CustomerID, Customer_BK, Accountnumber, ..., 
  StartDate, EndDate, IsCurrent
)
VALUES (generated_id, customer_id, account_number, ..., TODAY, NULL, 1)
```

**Subsequent Runs (Incremental):**
```
For each incoming record:

IF (Customer_BK, Accountnumber) NOT IN (current active records):
  → INSERT new row with StartDate=TODAY, EndDate=NULL, IsCurrent=1

ELSE IF Type 1 columns changed (age, Balance, etc.):
  → UPDATE existing row: age=new_age, Balance=new_balance, etc.

ELSE IF Type 2 columns changed (state or AccountStatus):
  → UPDATE old row: EndDate=TODAY-1, IsCurrent=0
  → INSERT new row: StartDate=TODAY, EndDate=NULL, IsCurrent=1, with new state/status

ELSE (no changes):
  → No action (skip)
```

**Historical Query - Address Changes:**
```sql
SELECT * FROM customer_account
WHERE Customer_BK = 123 
  AND state = 'California'
ORDER BY StartDate DESC
-- Shows complete history of customer relocations
```

---

### 5. FactTransaction - Incremental Load with Watermark
**Materialization:** `incremental`
**Description:** Append-only fact table using transaction date watermarking

**Characteristics:**
- `TransactionID` (surrogate PK, generated)
- `Transactionbk` (business key, unique)
- Contains foreign key references to all dimensions
- Rows are **never updated** (immutable fact table)
- Only new transactions are loaded on each run

**dbt Implementation:**
```yaml
materialized = "incremental"
alias = "fact_transaction"
unique_key = "Transactionbk"
```

**Watermark Strategy:**

**First Run (Full Refresh):**
```sql
INSERT INTO fact_transaction (all columns from source)
-- Loads all historical transactions
```

**Subsequent Runs (Incremental):**
```sql
INSERT INTO fact_transaction
WHERE TransactionDate > (
  SELECT MAX(TransactionDate) FROM fact_transaction
)
-- Loads only NEW transactions since last load
```

**Key Benefits:**
- Eliminates duplicate rows
- Minimizes network/I/O on large datasets
- Idempotent: second run with no new data inserts 0 rows
- Maintains referential integrity with dimension surrogate keys

**Example Query - Incremental Logic:**
```python
# dbt automatically uses is_incremental() to apply watermark
{% if is_incremental() %}
  where transaction_date > (select coalesce(max(transaction_date), '1900-01-01') from {{ this }})
{% endif %}
```

---

## Foreign Key Resolution (Lookups)

All fact table foreign keys are resolved via dimension lookups:

| FK Column | Links To | Join Key | SCD Filter |
|-----------|----------|----------|-----------|
| TransactionTypeID | dim_transaction | TransactionBK | WHERE IsCurrent = 1 |
| AccountNumber | customer_account | Customer_BK + Accountnumber | WHERE IsCurrent = 1 |
| AtmId | dim_atm_branch | AtmBk | (no filter, Type 1) |
| TransactionDate (as DateSK) | DimDate | DateSK | (no filter, Type 0) |

---

## Materialization Decision Matrix

| Model | Reason for Choice |
|-------|-------------------|
| **DimDate (TABLE)** | Static, never updated; full table refresh each run is no-op |
| **DimAtmBranch (TABLE)** | SCD Type 1 only; can replace entire table safely |
| **DimTransaction (INCREMENTAL)** | SCD Type 2 requires history preservation; incremental appends only |
| **DimAccountCustomer (INCREMENTAL)** | SCD Type 2 on state/status; must preserve old rows with EndDate |
| **FactTransaction (INCREMENTAL)** | Watermark-based; only new transactions inserted |

---

## Testing & Validation

### 1. Verify No Duplicates
```sql
-- Should return 0 rows
SELECT TransactionBK, COUNT(*)
FROM fact_transaction
GROUP BY TransactionBK
HAVING COUNT(*) > 1
```

### 2. Verify SCD Type 2 History
```sql
-- Should show multiple versions per business key if changes occurred
SELECT Customer_BK, state, COUNT(*) as versions
FROM customer_account
WHERE Customer_BK = 123
GROUP BY Customer_BK, state
```

### 3. Verify IsCurrent Flag
```sql
-- Should have exactly 1 row per business key with IsCurrent=1
SELECT TransactionBK, COUNT(*)
FROM dim_transaction
WHERE IsCurrent = 1
GROUP BY TransactionBK
HAVING COUNT(*) != 1
```

### 4. Test Idempotency
```
1st Run: dbt run
2nd Run (same day): dbt run
-- Should insert 0 new fact rows if no new source transactions
```

---

## Performance Considerations

1. **Incremental Models:** Much faster than full refresh for large tables
2. **Unique Keys:** Enable safe upsert/merge operations in some databases
3. **Indexes:** Applied to dimension tables for FK lookup performance
4. **Caching:** All dimension tables should be cached in memory during fact load

---

## References
- SSIS ETL Project Documentation: Section 4 (SCD Type Decision Matrix)
- dbt Materialization: https://docs.getdbt.com/docs/build/materializations
- dbt Incremental: https://docs.getdbt.com/docs/build/incremental-models
