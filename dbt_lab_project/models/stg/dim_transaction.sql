{{
  config(
    materialized = "incremental",
    alias = "dim_transaction",
    unique_key = ["TransactionBK", "StartDate"],
    merge_update_columns = ['EndDate', 'IsCurrent'],
    on_schema_change = "append_new_columns"
  )
}}

with transaction_type_raw as (
    select distinct
        [Transaction_TypeId] as transaction_type_id,
        [TransactionType] as transaction_type
    from {{ source('union_bank', 'transactions') }}
),
source_data as (
    select
        transaction_type_id as TransactionBK,
        transaction_type as TransactionType
    from transaction_type_raw
)

{% if is_incremental() %}
    , current_target as (
        select * from {{ this }} where IsCurrent = 1
    )
    
    , records_to_insert as (
        select 
            s.TransactionBK, s.TransactionType,
            cast(getdate() as date) as StartDate,
            cast(null as date) as EndDate,
            cast(1 as bit) as IsCurrent
        from source_data s
        left join current_target t 
            on s.TransactionBK = t.TransactionBK
        where t.TransactionBK is null 
           or s.TransactionType != t.TransactionType
    )
    
    , records_to_close as (
        select 
            t.TransactionBK, t.TransactionType,
            t.StartDate, 
            cast(getdate() as date) as EndDate, 
            cast(0 as bit) as IsCurrent
        from current_target t
        inner join source_data s 
            on t.TransactionBK = s.TransactionBK
        where s.TransactionType != t.TransactionType
    )

    , final_incremental as (
        select * from records_to_insert
        union all
        select * from records_to_close
    )
    
    select 
        convert(varchar(64), hashbytes('SHA2_256', concat(cast(TransactionBK as varchar), '|', cast(StartDate as varchar(10)))), 2) as Transaction_SK,
        *
    from final_incremental

{% else %}
    select 
        convert(varchar(64), hashbytes('SHA2_256', concat(cast(TransactionBK as varchar), '|', '1900-01-01')), 2) as Transaction_SK,
        TransactionBK,
        TransactionType,
        cast('1900-01-01' as date) as StartDate,
        cast(null as date) as EndDate,
        cast(1 as bit) as IsCurrent
    from source_data
{% endif %}