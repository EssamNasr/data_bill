-- This test will FAIL if it finds any rows where the EndDate is prior to the StartDate
select
    Customer_SK,
    StartDate,
    EndDate
from {{ ref('customer_account') }}
where EndDate is not null 
  and EndDate < StartDate