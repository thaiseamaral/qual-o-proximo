-- Uma linha por obra, juntando duas fontes: UCSD (Goodreads) e Open Library.
-- O MCP lê só desta camada. O porquê de cada regra está em docs/regras-de-negocio.md.
--
-- UCSD:
--   RN01 grão                 = uma linha por obra (id_obra_fonte)
--   RN02 edição representante = mais avaliações; desempate: tem sinopse, depois menor id_livro
--   RN03 qt_avaliacoes        = soma das edições
--   RN04 vlr_nota_media       = média ponderada pelas avaliações; sem avaliações, nota da representante
--   RN05 recortes             = infantil / jovem adulto se pelo menos uma edição for
--   RN07 gêneros              = estantes somadas por gênero; entra com >= 10% do maior gênero e >= 5 leitores
-- Open Library:
--   RN12 casamento            = obra com pelo menos 1 ISBN em comum com o UCSD é a mesma obra; o UCSD vence
--   RN13 nota                 = nunca é confiável (a referência de nota é o UCSD)
--   RN14 gêneros              = pelo menos um assunto do de-para genero_assunto
--   RN15 faixa etária         = assunto com "young adult" -> jovem adulto; "children"/"juvenile" -> infantil
-- As duas:
--   RN08 romantasia           = tem Fantasia e Romance
--   RN09 avaliação confiável  = fonte UCSD e 50 avaliações ou mais
--   RN11 apto a recomendar    = tem título e sinopse e não é box set (RN16)

with edicoes as (

    select
        id_livro,
        id_obra_fonte,
        ds_titulo,
        ds_titulo_sem_serie,
        ds_descricao,
        ds_idioma,
        nr_ano_publicacao,
        qt_paginas,
        vlr_nota_media,
        qt_avaliacoes,
        ds_url,
        ds_url_imagem,
        fl_infantil,
        fl_jovem_adulto,
        dt_carga
    from {{ ref('stg_ucsd__books') }}

),

representante as (

    select
        id_livro,
        id_obra_fonte,
        ds_titulo,
        ds_titulo_sem_serie,
        ds_descricao,
        ds_idioma,
        nr_ano_publicacao,
        qt_paginas,
        vlr_nota_media,
        ds_url,
        ds_url_imagem
    from edicoes
    qualify row_number() over (
        partition by id_obra_fonte
        order by qt_avaliacoes desc nulls last, ds_descricao is null, id_livro
    ) = 1

),

totais_obra as (

    select
        id_obra_fonte,
        count(*) as qt_edicoes,
        sum(qt_avaliacoes) as qt_avaliacoes,
        safe_divide(
            sum(vlr_nota_media * qt_avaliacoes),
            sum(if(vlr_nota_media is not null, qt_avaliacoes, null))
        ) as vlr_nota_ponderada,
        logical_or(fl_infantil) as fl_infantil,
        logical_or(fl_jovem_adulto) as fl_jovem_adulto,
        max(dt_carga) as dt_carga
    from edicoes
    group by id_obra_fonte

),

leitores_por_genero as (

    select
        representante.id_obra_fonte,
        mapa.ds_genero,
        sum(estante.qt_usuarios) as qt_leitores
    from representante
    inner join {{ ref('stg_ucsd__book_shelves') }} as estante
        on estante.id_livro = representante.id_livro
    inner join {{ ref('genero_estante') }} as mapa
        on mapa.ds_estante = estante.ds_estante
    group by representante.id_obra_fonte, mapa.ds_genero

),

generos as (

    select
        id_obra_fonte,
        array_agg(ds_genero order by qt_leitores desc, ds_genero) as ds_generos
    from (
        select
            id_obra_fonte,
            ds_genero,
            qt_leitores,
            max(qt_leitores) over (partition by id_obra_fonte) as qt_leitores_maior_genero
        from leitores_por_genero
    )
    where qt_leitores >= 0.10 * qt_leitores_maior_genero
        and qt_leitores >= 5
    group by id_obra_fonte

),

autores_ordenados as (

    -- ds_papel nulo = autor; preenchido = colaborador (ilustrador, editor, tradutor...)
    select
        representante.id_obra_fonte,
        ponte.id_autor,
        autor.ds_nome,
        autor.vlr_nota_media,
        ponte.ds_papel,
        row_number() over (
            partition by representante.id_obra_fonte
            order by ponte.ds_papel is not null, ponte.nr_ordem_autor
        ) as nr_ordem
    from representante
    inner join {{ ref('stg_ucsd__book_authors') }} as ponte
        on ponte.id_livro = representante.id_livro
    inner join {{ ref('stg_ucsd__authors') }} as autor
        on autor.id_autor = ponte.id_autor

),

autores as (

    select
        id_obra_fonte,
        string_agg(if(ds_papel is null, ds_nome, null), ', ' order by nr_ordem) as ds_autores,
        string_agg(if(ds_papel is not null, concat(ds_nome, ' (', ds_papel, ')'), null), ', ' order by nr_ordem) as ds_colaboradores
    from autores_ordenados
    group by id_obra_fonte

),

autor_principal as (

    select
        id_obra_fonte,
        id_autor as id_autor_principal,
        ds_nome as ds_autor_principal,
        vlr_nota_media as vlr_nota_media_autor
    from autores_ordenados
    where nr_ordem = 1

),

obra_ucsd as (

    select
        'ucsd' as ds_fonte,
        representante.id_obra_fonte as id_obra,
        representante.id_livro as id_livro_representante,
        representante.ds_titulo,
        representante.ds_titulo_sem_serie,
        regexp_extract(representante.ds_titulo, r'\(([^()]+?),?\s*#[0-9.]+\)\s*$') as ds_serie,
        safe_cast(regexp_extract(representante.ds_titulo, r'#([0-9.]+)\)\s*$') as float64) as nr_volume_serie,
        representante.ds_descricao,
        autores.ds_autores,
        autores.ds_colaboradores,
        autor_principal.id_autor_principal,
        autor_principal.ds_autor_principal,
        autor_principal.vlr_nota_media_autor,
        coalesce(generos.ds_generos, []) as ds_generos,
        generos.ds_generos[safe_offset(0)] as ds_genero_principal,
        representante.ds_idioma,
        representante.nr_ano_publicacao,
        representante.qt_paginas,
        totais_obra.qt_edicoes,
        coalesce(totais_obra.qt_avaliacoes, 0) as qt_avaliacoes,
        coalesce(totais_obra.vlr_nota_ponderada, representante.vlr_nota_media) as vlr_nota_media,
        totais_obra.fl_infantil,
        totais_obra.fl_jovem_adulto,
        representante.ds_url,
        representante.ds_url_imagem as ds_url_capa,
        totais_obra.dt_carga,
        false as fl_box_set
    from representante
    inner join totais_obra
        on totais_obra.id_obra_fonte = representante.id_obra_fonte
    left join generos
        on generos.id_obra_fonte = representante.id_obra_fonte
    left join autores
        on autores.id_obra_fonte = representante.id_obra_fonte
    left join autor_principal
        on autor_principal.id_obra_fonte = representante.id_obra_fonte

),

-- ---------------- Open Library ----------------

isbns_ucsd as (

    select distinct isbn
    from {{ ref('stg_ucsd__books') }},
        unnest([cd_isbn, cd_isbn13]) as isbn
    where isbn is not null

),

openlibrary as (

    select
        id_obra_openlibrary,
        ds_titulo,
        ds_autores,
        id_autor_openlibrary,
        nr_ano_publicacao,
        qt_edicoes,
        vlr_nota_media,
        qt_avaliacoes,
        ds_url_capa,
        ds_descricao,
        ds_isbns,
        ds_assuntos,
        ds_serie,
        fl_box_set,
        dt_carga
    from {{ ref('stg_openlibrary__works') }}

),

openlibrary_casadas as (

    -- RN12: pelo menos 1 ISBN em comum com o UCSD
    select distinct openlibrary.id_obra_openlibrary
    from openlibrary,
        unnest(openlibrary.ds_isbns) as isbn_openlibrary
    inner join isbns_ucsd
        on isbns_ucsd.isbn = isbn_openlibrary

),

assuntos_por_genero as (

    select
        openlibrary.id_obra_openlibrary,
        mapa.ds_genero,
        count(*) as qt_assuntos
    from openlibrary,
        unnest(openlibrary.ds_assuntos) as assunto
    inner join {{ ref('genero_assunto') }} as mapa
        on mapa.ds_assunto = lower(trim(assunto))
    group by openlibrary.id_obra_openlibrary, mapa.ds_genero

),

generos_openlibrary as (

    select
        id_obra_openlibrary,
        array_agg(ds_genero order by qt_assuntos desc, ds_genero) as ds_generos
    from assuntos_por_genero
    group by id_obra_openlibrary

),

obra_openlibrary as (

    select
        'openlibrary' as ds_fonte,
        openlibrary.id_obra_openlibrary as id_obra,
        cast(null as string) as id_livro_representante,
        openlibrary.ds_titulo,
        openlibrary.ds_titulo as ds_titulo_sem_serie,
        openlibrary.ds_serie,
        cast(null as float64) as nr_volume_serie,
        openlibrary.ds_descricao,
        openlibrary.ds_autores,
        cast(null as string) as ds_colaboradores,
        openlibrary.id_autor_openlibrary as id_autor_principal,
        split(openlibrary.ds_autores, ', ')[safe_offset(0)] as ds_autor_principal,
        cast(null as float64) as vlr_nota_media_autor,
        coalesce(generos_openlibrary.ds_generos, []) as ds_generos,
        generos_openlibrary.ds_generos[safe_offset(0)] as ds_genero_principal,
        cast(null as string) as ds_idioma,
        openlibrary.nr_ano_publicacao,
        cast(null as int64) as qt_paginas,
        openlibrary.qt_edicoes,
        coalesce(openlibrary.qt_avaliacoes, 0) as qt_avaliacoes,
        openlibrary.vlr_nota_media,
        exists(
            select 1 from unnest(openlibrary.ds_assuntos) as assunto
            where regexp_contains(lower(assunto), r'children|juvenile')
        ) as fl_infantil,
        exists(
            select 1 from unnest(openlibrary.ds_assuntos) as assunto
            where regexp_contains(lower(assunto), r'young adult')
        ) as fl_jovem_adulto,
        concat('https://openlibrary.org', openlibrary.id_obra_openlibrary) as ds_url,
        openlibrary.ds_url_capa,
        openlibrary.dt_carga,
        openlibrary.fl_box_set
    from openlibrary
    left join generos_openlibrary
        on generos_openlibrary.id_obra_openlibrary = openlibrary.id_obra_openlibrary
    where openlibrary.id_obra_openlibrary not in (
        select id_obra_openlibrary from openlibrary_casadas
    )

),

obra as (

    select
        ds_fonte,
        id_obra,
        id_livro_representante,
        ds_titulo,
        ds_titulo_sem_serie,
        ds_serie,
        nr_volume_serie,
        ds_descricao,
        ds_autores,
        ds_colaboradores,
        id_autor_principal,
        ds_autor_principal,
        vlr_nota_media_autor,
        ds_generos,
        ds_genero_principal,
        ds_idioma,
        nr_ano_publicacao,
        qt_paginas,
        qt_edicoes,
        qt_avaliacoes,
        vlr_nota_media,
        fl_infantil,
        fl_jovem_adulto,
        ds_url,
        ds_url_capa,
        dt_carga,
        fl_box_set
    from obra_ucsd

    union all

    select
        ds_fonte,
        id_obra,
        id_livro_representante,
        ds_titulo,
        ds_titulo_sem_serie,
        ds_serie,
        nr_volume_serie,
        ds_descricao,
        ds_autores,
        ds_colaboradores,
        id_autor_principal,
        ds_autor_principal,
        vlr_nota_media_autor,
        ds_generos,
        ds_genero_principal,
        ds_idioma,
        nr_ano_publicacao,
        qt_paginas,
        qt_edicoes,
        qt_avaliacoes,
        vlr_nota_media,
        fl_infantil,
        fl_jovem_adulto,
        ds_url,
        ds_url_capa,
        dt_carga,
        fl_box_set
    from obra_openlibrary

)

select
    ds_fonte,
    id_obra,
    id_livro_representante,
    ds_titulo,
    ds_titulo_sem_serie,
    ds_serie,
    nr_volume_serie,
    ds_descricao,
    ds_autores,
    ds_colaboradores,
    id_autor_principal,
    ds_autor_principal,
    round(vlr_nota_media_autor, 2) as vlr_nota_media_autor,
    coalesce(ds_generos, []) as ds_generos,
    ds_genero_principal,
    coalesce('Fantasia' in unnest(ds_generos) and 'Romance' in unnest(ds_generos), false) as fl_romantasia,
    ds_idioma,
    nr_ano_publicacao,
    qt_paginas,
    qt_edicoes,
    qt_avaliacoes,
    round(vlr_nota_media, 2) as vlr_nota_media,
    ds_fonte = 'ucsd' and qt_avaliacoes >= 50 as fl_avaliacao_confiavel,
    case
        when vlr_nota_media is null then 'Sem nota'
        when vlr_nota_media >= 4.20 then 'Excelente'
        when vlr_nota_media >= 4.00 then 'Muito boa'
        when vlr_nota_media >= 3.70 then 'Boa'
        else 'Regular'
    end as ds_faixa_nota,
    fl_infantil,
    fl_jovem_adulto,
    ds_titulo is not null and ds_descricao is not null and not fl_box_set as fl_apto_recomendacao,
    ds_url,
    ds_url_capa,
    dt_carga
from obra
