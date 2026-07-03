{{
  config(
    materialized = "table",
    alias = "customer_account"
  )
}}

with customer_raw as (
    select
        customer_id,
        [First Na] as first_name,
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
        status,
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
)

select
    c.customer_id as CustomerID,
    c.customer_id as Customer_BK,
    a.account_number as Accountnumber,
    a.account_type as AccountType,
    a.balance as Balance,
    card.cardnumber as CardNumber,
    card.card_type as CardType,
    card.card_status as CardStatus,
    card.expiry_date as ExpiryDate,
    concat(c.first_name, ' ', c.last_name) as fullname,
    c.state as state,
    c.age as age,
    c.gender as gender,
    c.bd as DB,
    null as StartDate,
    null as EndDate,
    a.status as AccountStatus
from customer_raw c
left join account_raw a on c.customer_id = a.customer_id
left join card_raw card on a.account_number = card.account_number
