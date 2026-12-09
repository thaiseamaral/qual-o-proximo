-- Estantes que os leitores do Goodreads criaram e onde colocaram cada livro (popular_shelves).
-- Uma linha por livro x estante. Tem ruído (to-read, owned...): o gênero é decidido na gold.
-- distinct: um livro que está nos dois recortes não pode duplicar suas estantes.

with origem as (

    select payload
    from {{ source('ucsd', 'raw_ucsd_books_children') }}

    union all

    select payload
    from {{ source('ucsd', 'raw_ucsd_books_young_adult') }}

)

select distinct
    json_value(origem.payload, '$.book_id') as id_livro,
    lower(trim(json_value(estante, '$.name'))) as ds_estante,
    safe_cast(json_value(estante, '$.count') as int64) as qt_usuarios
from origem,
    unnest(json_query_array(origem.payload, '$.popular_shelves')) as estante
