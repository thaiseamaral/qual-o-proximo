with origem as (

    select
        payload,
        id_carga,
        dt_carga
    from {{ source('ucsd', 'raw_ucsd_books') }}

)

select
    json_value(payload, '$.book_id') as id_livro,
    nullif(json_value(payload, '$.work_id'), '') as id_obra_fonte,
    nullif(trim(json_value(payload, '$.title')), '') as ds_titulo,
    nullif(trim(json_value(payload, '$.title_without_series')), '') as ds_titulo_sem_serie,
    nullif(trim(json_value(payload, '$.description')), '') as ds_descricao,
    nullif(json_value(payload, '$.isbn'), '') as cd_isbn,
    nullif(json_value(payload, '$.isbn13'), '') as cd_isbn13,
    nullif(json_value(payload, '$.language_code'), '') as ds_idioma,
    nullif(trim(json_value(payload, '$.publisher')), '') as ds_editora,
    safe_cast(nullif(json_value(payload, '$.publication_year'), '') as int64) as nr_ano_publicacao,
    safe_cast(nullif(json_value(payload, '$.num_pages'), '') as int64) as qt_paginas,
    round(safe_cast(nullif(json_value(payload, '$.average_rating'), '') as float64), 2) as vlr_nota_media,
    safe_cast(nullif(json_value(payload, '$.ratings_count'), '') as int64) as qt_avaliacoes,
    safe_cast(nullif(json_value(payload, '$.is_ebook'), '') as bool) as fl_ebook,
    nullif(json_value(payload, '$.url'), '') as ds_url,
    nullif(json_value(payload, '$.image_url'), '') as ds_url_imagem,
    id_carga,
    dt_carga
from origem
