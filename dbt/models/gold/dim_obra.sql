-- Uma linha por obra (id_obra_fonte), com as regras de negócio decididas em 08/12/2026.
-- O MCP lê só desta camada.
--
-- Regras:
--   edição representante  = mais avaliações; desempate: tem sinopse, depois menor id_livro
--   qt_avaliacoes         = soma das edições
--   vlr_nota_media        = média ponderada pelas avaliações; sem avaliações, nota da representante
--   recortes              = a obra é infantil / jovem adulto se pelo menos uma edição for
--   gêneros               = estantes da representante somadas por gênero; entra o gênero com
--                           pelo menos 10% dos leitores do maior gênero e no mínimo 5 leitores
--   romantasia            = tem Fantasia e Romance
--   avaliação confiável   = 50 avaliações ou mais
--   apto a recomendar     = tem título e sinopse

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

obra as (

    select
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
        generos.ds_generos,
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
        totais_obra.dt_carga
    from representante
    inner join totais_obra
        on totais_obra.id_obra_fonte = representante.id_obra_fonte
    left join generos
        on generos.id_obra_fonte = representante.id_obra_fonte
    left join autores
        on autores.id_obra_fonte = representante.id_obra_fonte
    left join autor_principal
        on autor_principal.id_obra_fonte = representante.id_obra_fonte

)

select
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
    qt_avaliacoes >= 50 as fl_avaliacao_confiavel,
    case
        when vlr_nota_media is null then 'Sem nota'
        when vlr_nota_media >= 4.20 then 'Excelente'
        when vlr_nota_media >= 4.00 then 'Muito boa'
        when vlr_nota_media >= 3.70 then 'Boa'
        else 'Regular'
    end as ds_faixa_nota,
    fl_infantil,
    fl_jovem_adulto,
    ds_titulo is not null and ds_descricao is not null as fl_apto_recomendacao,
    ds_url,
    ds_url_capa,
    dt_carga
from obra
