{{
  config(
    materialized = "table",
    alias = "dim_date"
  )
}}

with date_raw as (
    select
        [DateSK] as date_sk,
        [Date] as date,
        [Day] as day,
        [DaySuffix] as day_suffix,
        [DayOfWeek] as day_of_week,
        [DOWInMonth] as dow_in_month,
        [DayOfYear] as day_of_year,
        [WeekOfYear] as week_of_year,
        [WeekOfMonth] as week_of_month,
        [Month] as month,
        [MonthName] as month_name,
        [Quarter] as quarter,
        [QuarterName] as quarter_name,
        [Year] as year,
        [StandardDate] as standard_date,
        [HolidayText] as holiday_text
    from {{ source('union_bank', 'dimdate') }}
)

select
    date_sk as DateSK,
    date as Date,
    day as Day,
    day_suffix as DaySuffix,
    day_of_week as DayOfWeek,
    dow_in_month as DOWInMonth,
    day_of_year as DayOfYear,
    week_of_year as WeekOfYear,
    week_of_month as WeekOfMonth,
    month as Month,
    month_name as MonthName,
    quarter as Quarter,
    quarter_name as QuarterName,
    year as Year,
    standard_date as StandardDate,
    holiday_text as HolidayText
from date_raw