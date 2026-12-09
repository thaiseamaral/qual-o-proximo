-- Por padrão, o dbt junta o dataset do profile com o +schema da pasta (ex.: dev_silver).
-- Esta macro usa o nome da camada exatamente como está no dbt_project.yml: silver e gold.
-- Sem +schema, o modelo vai para o dataset do profile.

{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
