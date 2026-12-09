-- Obras da Open Library: uma linha por obra (key), juntando a busca com o /works (sinopse).
-- A bronze é append: de cada obra fica só a carga mais recente (decidido em 09/12/2026).
-- Nada é removido aqui: box sets ficam marcados com fl_box_set e a gold decide.

with busca as (

    select
        json_value(payload, '$.key') as id_obra_openlibrary,
        payload,
        dt_carga
    from {{ source('openlibrary', 'raw_openlibrary_search') }}
    qualify row_number() over (
        partition by json_value(payload, '$.key')
        order by dt_carga desc
    ) = 1

),

obras as (

    select
        id_obra_openlibrary,
        payload,
        dt_carga
    from {{ source('openlibrary', 'raw_openlibrary_works') }}
    qualify row_number() over (
        partition by id_obra_openlibrary
        order by dt_carga desc
    ) = 1

),

listas as (

    select
        id_obra_openlibrary,
        array(
            select json_value(autor)
            from unnest(json_query_array(payload, '$.author_name')) as autor with offset as ordem
            order by ordem
        ) as ds_lista_autores,
        array(
            select distinct regexp_replace(json_value(isbn), r'[^0-9Xx]', '')
            from unnest(json_query_array(payload, '$.isbn')) as isbn
        ) as ds_isbns,
        array(
            select json_value(assunto)
            from unnest(json_query_array(payload, '$.subject')) as assunto with offset as ordem
            order by ordem
        ) as ds_assuntos
    from busca

),

series as (

    -- "Serie:Caraval", "Series:Once_Upon_a_Broken_Heart", "series:Once Upon a Broken Heart (#2)"
    select
        listas.id_obra_openlibrary,
        array(
            select trim(regexp_replace(
                replace(regexp_extract(assunto, r'(?i)^series?:(.+)$'), '_', ' '),
                r'\s*\(#[0-9.]+\)\s*$', ''
            ))
            from unnest(listas.ds_assuntos) as assunto with offset as ordem
            where regexp_contains(assunto, r'(?i)^series?:')
            order by ordem
        )[safe_offset(0)] as ds_serie
    from listas

)

select
    busca.id_obra_openlibrary,
    nullif(trim(json_value(busca.payload, '$.title')), '') as ds_titulo,
    array_to_string(listas.ds_lista_autores, ', ') as ds_autores,
    json_value(busca.payload, '$.author_key[0]') as id_autor_openlibrary,
    safe_cast(json_value(busca.payload, '$.first_publish_year') as int64) as nr_ano_publicacao,
    safe_cast(json_value(busca.payload, '$.edition_count') as int64) as qt_edicoes,
    round(safe_cast(json_value(busca.payload, '$.ratings_average') as float64), 2) as vlr_nota_media,
    safe_cast(json_value(busca.payload, '$.ratings_count') as int64) as qt_avaliacoes,
    if(
        json_value(busca.payload, '$.cover_i') is not null,
        concat('https://covers.openlibrary.org/b/id/', json_value(busca.payload, '$.cover_i'), '-M.jpg'),
        null
    ) as ds_url_capa,
    -- description vem como texto ou como {"type": "/type/text", "value": "..."}
    nullif(trim(coalesce(
        json_value(obras.payload, '$.description'),
        json_value(obras.payload, '$.description.value')
    )), '') as ds_descricao,
    listas.ds_isbns,
    listas.ds_assuntos,
    series.ds_serie,
    'book_set' in unnest(listas.ds_assuntos) as fl_box_set,
    busca.dt_carga
from busca
inner join listas
    on listas.id_obra_openlibrary = busca.id_obra_openlibrary
inner join series
    on series.id_obra_openlibrary = busca.id_obra_openlibrary
left join obras
    on obras.id_obra_openlibrary = busca.id_obra_openlibrary
