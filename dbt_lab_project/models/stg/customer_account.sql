{{
  config(
    materialized = "incremental",
    alias = "stg_customer_account",
    unique_key = ["Customer_BK", "Accountnumber", "StartDate"],
    merge_update_columns = ['EndDate', 'IsCurrent'],
    on_schema_change = "append_new_columns",
  )
}}

with customer_raw as (
    select
        customer_id as Customer_BK,
        [First Name] as first_name,
        [Last Name] as last_name,
        email,
        state,
        age,
        gender,
        bd
    from {{ source('union_bank', 'customer') }}
),
account_raw as (
    select
        [Customer ID] as customer_id,
        [Account Number] as account_number,
        [Account Type] as account_type,
        balance,
        status as account_status,
        [Branch ID] as branch_id
    from {{ source('union_bank', 'account') }}
),
card_raw as (
    select
        cardnumber,
        card_type,
        card_status,
        expiry_date,
        csv,
        [Account_Number] as account_number
    from {{ source('union_bank', 'card') }}
),
--2892
source_data as (
    select
        c.Customer_BK,
        a.account_number as Accountnumber,
        a.account_type as AccountType,
        a.balance as Balance,
        card.cardnumber as CardNumber,
        card.card_type as CardType,
        card.card_status as CardStatus,
        card.expiry_date as ExpiryDate,
        concat(c.first_name, ' ', c.last_name) as fullname,
        c.state,
        c.age,
        {{ normalize_gender('c.gender') }} as gender,
        c.bd as DB,
        a.account_status as AccountStatus
    from customer_raw c
    left join account_raw a on c.Customer_BK = a.customer_id
    left join card_raw card on a.account_number = card.account_number
)

{% if is_incremental() %}
    , current_target as (
        select 
        --Why this is massive: Instead of loading 15+ wide columns into memory for millions of rows, SQL Server only loads 7 narrow columns. The memory footprint drops by 70%+
            Customer_BK, Accountnumber, StartDate, state, AccountStatus, Balance, CardStatus
        from {{ this }} 
        where IsCurrent = 1
          -- Only load target records that actually exist in today's source data!
          and exists (
              select 1 
              from source_data s 
              where s.Customer_BK = {{ this }}.Customer_BK 
                and s.Accountnumber = {{ this }}.Accountnumber
          )
    )
    
    , records_to_insert as (
        select 
            s.Customer_BK, s.Accountnumber, s.AccountType, s.Balance, s.CardNumber, 
            s.CardType, s.CardStatus, s.ExpiryDate, s.fullname, s.state, s.age, 
            s.gender, s.DB, s.AccountStatus,
            cast(getdate() as date) as StartDate,
            cast(null as date) as EndDate,
            cast(1 as bit) as IsCurrent
        from source_data s
        left join current_target t 
            on s.Customer_BK = t.Customer_BK and s.Accountnumber = t.Accountnumber
        where t.Customer_BK is null
           or s.state != t.state         
           or s.AccountStatus != t.AccountStatus
           or s.Balance != t.Balance 
           or s.CardStatus != t.CardStatus
    )
    
    , records_to_close as (
        select 
            s.Customer_BK, s.Accountnumber, s.AccountType, s.Balance, s.CardNumber, 
            s.CardType, s.CardStatus, s.ExpiryDate, s.fullname, s.state, s.age, 
            s.gender, s.DB, s.AccountStatus, 
            
            t.StartDate, -- The ONLY thing we absolutely need from the target!
            cast(getdate() as date) as EndDate, 
            cast(0 as bit) as IsCurrent
        from current_target t
        inner join source_data s 
            on t.Customer_BK = s.Customer_BK and t.Accountnumber = s.Accountnumber
        where s.state != t.state 
           or s.AccountStatus != t.AccountStatus
           or s.Balance != t.Balance 
           or s.CardStatus != t.CardStatus
    )

    , final_incremental as (
        select * from records_to_insert
        union all
        select * from records_to_close
    )

    select 
        convert(varchar(64), hashbytes('SHA2_256', concat(cast(Customer_BK as varchar), '|', cast(Accountnumber as varchar), '|', cast(StartDate as varchar(10)))), 2) as Customer_SK,
        * from final_incremental

{% else %}
    select 
        convert(varchar(64), hashbytes('SHA2_256', concat(cast(Customer_BK as varchar), '|', cast(Accountnumber as varchar), '|', '1900-01-01')), 2) as Customer_SK,
        Customer_BK, Accountnumber, AccountType, Balance, CardNumber, CardType, CardStatus, ExpiryDate, fullname, state, age, gender, DB, AccountStatus, 
        cast('1900-01-01' as date) as StartDate, cast(null as date) as EndDate, cast(1 as bit) as IsCurrent
    from source_data
{% endif %}


--CREATE NONCLUSTERED INDEX IX_CustomerAccount_Active
--ON Banking_DWH.dbo.customer_account (Customer_BK, Accountnumber)
--INCLUDE (StartDate, state, AccountStatus, Balance, CardStatus)
--WHERE IsCurrent = 1;
--Why this is massive: When dbt executes your current_target query, SQL Server won't even touch the main table. It will instantly read this tiny, highly-optimized index that already contains the exact 7 columns you requested. The query will execute in milliseconds, regardless of how many millions of historical rows exist.