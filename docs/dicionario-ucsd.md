# Dicionário de dados — Goodreads Dataset (UCSD)

Requisito R3 da spec da fase 1. Levantado com consultas na camada raw em 07/12/2026.

## raw_ucsd_books (goodreads_books_children.json.gz)

Amostra de 10.000 livros. As 29 chaves aparecem em todas as linhas; o que varia é o valor vir vazio (`""`).

| Chave | Tipo no JSON | Preenchimento na amostra | Uso no staging |
| --- | --- | --- | --- |
| book_id | texto (número) | 100%, 10.000 distintos | `id_livro` (chave) |
| work_id | texto (número) | — | `id_obra_fonte` (agrupa edições da mesma obra) |
| title | texto | 100% | `ds_titulo` |
| title_without_series | texto | — | `ds_titulo_sem_serie` |
| description | texto | 87,95% | `ds_descricao` |
| authors | lista de `{author_id, role}` | 100% com pelo menos 1 autor | `stg_ucsd__book_authors` |
| isbn | texto | — | `cd_isbn` |
| isbn13 | texto | 87,88% | `cd_isbn13` |
| language_code | texto | — (há vazios) | `ds_idioma` |
| publisher | texto | — | `ds_editora` |
| publication_year | texto (número) | — | `nr_ano_publicacao` |
| num_pages | texto (número) | — | `qt_paginas` |
| average_rating | texto (decimal) | — | `vlr_nota_media` |
| ratings_count | texto (número) | — | `qt_avaliacoes` |
| is_ebook | texto (`true`/`false`) | — | `fl_ebook` |
| url | texto | — | `ds_url` |
| image_url | texto | — | `ds_url_imagem` |
| similar_books | lista de book_id | — | não usado no staging; candidato para avaliar a recomendação (fase 2) |
| popular_shelves | lista de `{count, name}` | — | não usado no staging; candidato a gênero/tema (fase 2) |
| series | lista de ids de série | — | não usado |
| asin, kindle_asin | texto | — | não usado (Kindle, fase 4) |
| country_code, edition_information, format, link, publication_day, publication_month, text_reviews_count | texto | — | não usados |

`—` = preenchimento ainda não medido.

## raw_ucsd_authors (goodreads_book_authors.json.gz)

Arquivo completo: 829.529 autores.

| Chave | Tipo no JSON | Uso no staging |
| --- | --- | --- |
| author_id | texto (número) | `id_autor` (chave) |
| name | texto | `ds_nome` |
| average_rating | texto (decimal) | `vlr_nota_media` |
| ratings_count | texto (número) | `qt_avaliacoes` |
| text_reviews_count | texto (número) | `qt_resenhas` |

## Decisões tomadas a partir do levantamento

- Todos os campos chegam como texto no JSON, inclusive números. O staging converte com `safe_cast`, que devolve nulo em vez de falhar se vier algo inválido.
- Texto vazio (`""`) vira nulo com `nullif`.
- `authors` traz só o id e o papel (`role`, ex.: "Editor"); o nome vem do arquivo de autores.
- `work_id` define a obra: várias edições (`book_id`) da mesma obra devem virar um único `id_obra` no core.
- 5 autores vêm com `name` vazio na fonte. Nenhum aparece nos livros da amostra; o teste de nome não nulo é um aviso (warn), não um erro.