-- Um livro pode ter vários autores (autor, ilustrador, editor...).
-- O campo authors é uma lista dentro do JSON; aqui cada item vira uma linha.
-- distinct: um livro que está nos dois recortes não pode duplicar seus autores.

with origem as (

    select payload
    from {{ source('ucsd', 'raw_ucsd_books_children') }}

    union all

    select payload
    from {{ source('ucsd', 'raw_ucsd_books_young_adult') }}

)

select distinct
    json_value(origem.payload, '$.book_id') as id_livro,
    json_value(autor, '$.author_id') as id_autor,
    nullif(json_value(autor, '$.role'), '') as ds_papel,
    ordem_autor + 1 as nr_ordem_autor
from origem,
    unnest(json_query_array(origem.payload, '$.authors')) as autor with offset as ordem_autor
