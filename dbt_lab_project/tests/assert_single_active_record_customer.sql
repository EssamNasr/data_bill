-- This test checks that no single Account has more than one active record
select
    Customer_BK,
    Accountnumber,
    count(*) as active_record_count
from {{ ref('customer_account') }}
where IsCurrent = 1
group by 
    Customer_BK, 
    Accountnumber
having count(*) > 1