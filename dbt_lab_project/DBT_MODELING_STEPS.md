# DBT Modeling Learning Steps

This document explains how to write and build the customer account model in dbt, configure the source definitions, and run the model with its upstream dependencies.

## 1. Configure `sources.yml`

Create or update `models/source/sources.yml` with the SQL Server source tables used by this model:

```yaml
version: 2

sources:
  - name: union_bank
    database: Union_Bank
    schema: dbo
    tables:
      - name: customer
      - name: customer_phones
      - name: account
      - name: card
```

Why this is important:
- `name` is the source block name used in the model.
- `database` and `schema` tell dbt where the source tables live.
- each `table` entry defines one source table referenced by `source('union_bank', '<table>')`.

## 2. Create the model SQL file

Create `models/stg/customer_account.sql` (or the model file name your assignment requires). In that file:

- add a top-level `config()` block
- use `{{ source('union_bank', 'customer') }}` and other source references
- read the source tables through CTEs
- join the sources together and select the final fields

Example structure:

```sql
{{ config(
    materialized='table',
    alias='customer_account',
    schema='stg',
    tags=['star_schema', 'customer', 'account'],
    description='Customer account model combining customer, account, card, and phone data',
    persist_docs={'relation': true, 'columns': true}
) }}

with customer_raw as (
    select
        [Customer_ID] as customer_id,
        [First Name] as first_name,
        [Last Name] as last_name,
        [Email] as email,
        [State] as state,
        [Age] as age,
        [Gender] as gender,
        [BD] as bd
    from {{ source('union_bank', 'customer') }}
),
account_raw as (
    select
        [Customer ID] as customer_id,
        [Account Number] as account_number,
        [Account Type] as account_type,
        [Balance] as balance,
        [Status] as status,
        [Branch ID] as branch_id
    from {{ source('union_bank', 'account') }}
),
card_raw as (
    select
        [CardNumber] as cardnumber,
        [Card_Type] as card_type,
        [Card_Status] as card_status,
        [Expiry_Date] as expiry_date,
        [CSV] as csv,
        [Account_Number] as account_number
    from {{ source('union_bank', 'card') }}
)

select
    c.customer_id,
    c.first_name,
    c.last_name,
    c.email,
    c.state,
    c.age,
    c.gender,
    c.bd,
    a.account_number,
    a.account_type,
    a.balance,
    a.status as account_status,
    a.branch_id,
    card.cardnumber as card_number,
    card.card_type,
    card.card_status,
    card.expiry_date,
    card.csv
from customer_raw c
left join account_raw a on c.customer_id = a.customer_id
left join card_raw card on a.account_number = card.account_number
```

## 3. Understand the important dbt configs

For SQL Server, the key configs are:

- `materialized='table'`
  - builds a physical table in the target database.
- `alias='...'
  - changes the final table name if needed.
- `schema='stg'`
  - writes the model into the `stg` schema.
- `tags=[...]`
  - helps organize and select models in dbt.
- `description='...'`
  - appears in dbt docs and metadata.
- `persist_docs={ 'relation': true, 'columns': true }`
  - preserves documentation metadata for this model.

Avoid adapter-specific configs like `cluster_by` or `dist` unless your SQL Server adapter explicitly supports them.

## 4. Build the model in dbt

From the project root, run the model:

```bash
dbt run --models stg.customer_account
```

## 5. View lineage

To see the lineage and confirm dependencies:

```bash
dbt docs generate
dbt docs serve
```

This shows how `source()` and `ref()` create the model graph, making it easy to verify the upstream relationships.

## Summary

1. Define sources in `models/source/sources.yml`
2. Write `models/stg/customer_account.sql` with `config()` and source references
3. Use SQL Server–appropriate dbt configs
4. Run the model with `dbt run --models stg.customer_account`
5. Inspect lineage with `dbt docs generate` and `dbt docs serve`

These steps provide a complete dbt workflow for students: source configuration, model creation, configuration, build execution, and dependency validation.