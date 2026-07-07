{{
  config(
    materialized = "incremental",
    alias = "dim_atm_branch",
    unique_key = ["AtmBk", "StartDate"],
    merge_update_columns = ['EndDate', 'IsCurrent'],
    on_schema_change = "append_new_columns"
  )
}}

with atm_raw as (
    select
        [ATM] as atm_id,
        [Location] as atm_location,
        [ATM Status] as atm_status,
        [Branch] as branch_id
    from {{ source('union_bank', 'atm') }}
),
branch_raw as (
    select
        [BranchId] as branch_id,
        [BranchName] as branch_name
    from {{ source('union_bank', 'branch') }}
),
source_data as (
    select
        a.atm_id as AtmBk,
        b.branch_id as BranchID,
        b.branch_name as BranchName,
        a.atm_location as BranchLocation,
        a.atm_status as AtmStatus
    from atm_raw a
    left join branch_raw b on a.branch_id = b.branch_id
)

{% if is_incremental() %}
    , current_target as (
        select * from {{ this }} where IsCurrent = 1
    )
    
    , records_to_insert as (
        select 
            s.AtmBk, s.BranchID, s.BranchName, s.BranchLocation, s.AtmStatus,
            cast(getdate() as date) as StartDate,
            cast(null as date) as EndDate,
            cast(1 as bit) as IsCurrent
        from source_data s
        left join current_target t 
            on s.AtmBk = t.AtmBk
        where t.AtmBk is null 
           or s.BranchID != t.BranchID 
           or s.BranchName != t.BranchName 
           or s.BranchLocation != t.BranchLocation 
           or s.AtmStatus != t.AtmStatus
    )
    
    , records_to_close as (
        select 
            t.AtmBk, t.BranchID, t.BranchName, t.BranchLocation, t.AtmStatus,
            t.StartDate, 
            cast(getdate() as date) as EndDate, 
            cast(0 as bit) as IsCurrent
        from current_target t
        inner join source_data s 
            on t.AtmBk = s.AtmBk
        where s.BranchID != t.BranchID 
           or s.BranchName != t.BranchName 
           or s.BranchLocation != t.BranchLocation 
           or s.AtmStatus != t.AtmStatus
    )

    , final_incremental as (
        select * from records_to_insert
        union all
        select * from records_to_close
    )
    
    select 
        convert(varchar(64), hashbytes('SHA2_256', concat(cast(AtmBk as varchar), '|', cast(StartDate as varchar(10)))), 2) as Atm_SK,
        * from final_incremental

{% else %}
    select 
        convert(varchar(64), hashbytes('SHA2_256', concat(cast(AtmBk as varchar), '|', '1900-01-01')), 2) as Atm_SK,
        AtmBk, BranchID, BranchName, BranchLocation, AtmStatus, 
        cast('1900-01-01' as date) as StartDate, cast(null as date) as EndDate, cast(1 as bit) as IsCurrent
    from source_data
{% endif %}