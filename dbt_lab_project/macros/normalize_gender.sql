{% macro normalize_gender(column_name) %}
    case
        when lower(trim(cast({{ column_name }} as varchar(50)))) in ('female', 'f') then 'F'
        when lower(trim(cast({{ column_name }} as varchar(50)))) in ('male', 'm') then 'M'
        else null
    end
{% endmacro %}

