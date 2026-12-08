with origem as (

    select
        payload,
        id_carga,
        dt_carga
    from {{ source('ucsd', 'raw_ucsd_authors') }}

)

select
    json_value(payload, '$.author_id') as id_autor,
    nullif(trim(json_value(payload, '$.name')), '') as ds_nome,
    round(safe_cast(nullif(json_value(payload, '$.average_rating'), '') as float64), 2) as vlr_nota_media,
    safe_cast(nullif(json_value(payload, '$.ratings_count'), '') as int64) as qt_avaliacoes,
    safe_cast(nullif(json_value(payload, '$.text_reviews_count'), '') as int64) as qt_resenhas,
    id_carga,
    dt_carga
from origem
