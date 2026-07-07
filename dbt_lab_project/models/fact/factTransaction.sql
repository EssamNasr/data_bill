{{
  config(
    materialized = "incremental",
    alias = "fact_transaction",
    unique_key = "Transactionbk",
    merge_update_columns = ['TransactionTypeID', 'AccountNumber', 'AtmId', 'TransactionDate', 'Amount'],
    on_schema_change = "append_new_columns"
  )
}}

with fact_raw as (
    select
        [TransactionID] as transaction_id,
        [Transactionbk] as transaction_bk,
        [Transaction_TypeId] as transaction_type_id,
        [Amount] as amount,
        [TransactionDate] as transaction_date,
        [Account_Number] as account_number,
        [ATM] as atm_id,
        [Createdat] as created_at
    from {{ source('union_bank', 'transactions') }}

    {% if is_incremental() %}
        where [TransactionDate] > (select coalesce(max(TransactionDate), '1900-01-01') from {{ this }})
    {% endif %}
)

select
    convert(varchar(64), hashbytes('SHA2_256', cast(f.transaction_bk as varchar)), 2) as TransactionID,
    f.transaction_bk as Transactionbk,
    dt.Transaction_SK as TransactionTypeID,
    dac.Customer_SK as AccountNumber,
    dab.Atm_SK as AtmId,
    dd.DateSK as TransactionDate,
    f.amount as Amount,
    f.created_at as Createdat
from fact_raw f

left join {{ ref('dim_transaction') }} dt 
    on f.transaction_type_id = dt.TransactionBK 
    and cast(f.transaction_date as date) >= dt.StartDate
    and cast(f.transaction_date as date) < coalesce(dt.EndDate, '9999-12-31')

left join {{ ref('customer_account') }} dac
    on f.account_number = dac.Accountnumber
    and cast(f.transaction_date as date) >= dac.StartDate
    and cast(f.transaction_date as date) < coalesce(dac.EndDate, '9999-12-31')

left join {{ ref('dim_atmbranch') }} dab
    on f.atm_id = dab.AtmBk
    and cast(f.transaction_date as date) >= dab.StartDate
    and cast(f.transaction_date as date) < coalesce(dab.EndDate, '9999-12-31')

left join {{ ref('dimDate') }} dd
    on cast(f.transaction_date as date) = cast(dd.Date as date)