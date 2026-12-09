-- Junta os recortes Children e Young Adult.
-- Um livro pode estar nos dois recortes: aqui ele vira uma linha só, com uma flag por recorte.

with origem as (

    select
        payload,
        'infantil' as ds_recorte,
        dt_carga
    from {{ source('ucsd', 'raw_ucsd_books_children') }}

    union all

    select
        payload,
        'jovem_adulto' as ds_recorte,
        dt_carga
    from {{ source('ucsd', 'raw_ucsd_books_young_adult') }}

),

livros as (

    -- distinct, e não max: se o mesmo livro vier com dados diferentes nos dois recortes,
    -- ele aparece duas vezes e o teste unique do id_livro acusa.
    select distinct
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
        nullif(json_value(payload, '$.image_url'), '') as ds_url_imagem
    from origem

),

recortes as (

    select
        json_value(payload, '$.book_id') as id_livro,
        logical_or(ds_recorte = 'infantil') as fl_infantil,
        logical_or(ds_recorte = 'jovem_adulto') as fl_jovem_adulto,
        max(dt_carga) as dt_carga
    from origem
    group by id_livro

)

select
    livros.id_livro,
    livros.id_obra_fonte,
    livros.ds_titulo,
    livros.ds_titulo_sem_serie,
    livros.ds_descricao,
    livros.cd_isbn,
    livros.cd_isbn13,
    livros.ds_idioma,
    livros.ds_editora,
    livros.nr_ano_publicacao,
    livros.qt_paginas,
    livros.vlr_nota_media,
    livros.qt_avaliacoes,
    livros.fl_ebook,
    livros.ds_url,
    livros.ds_url_imagem,
    recortes.fl_infantil,
    recortes.fl_jovem_adulto,
    recortes.dt_carga
from livros
inner join recortes
    on recortes.id_livro = livros.id_livro
