# Arquitetura e modelo de dados

O Qual o Próximo? é uma plataforma de recomendação de livros. O projeto nasceu de uma necessidade real: ajudar uma leitora jovem a escolher o próximo livro a partir do que ela já leu e gostou.

O foco é a camada de dados e a engenharia: camadas medalhão no BigQuery, regras de negócio decididas com dados, testes, CI e entrega para um agente de IA via MCP. O algoritmo de recomendação é propositalmente simples.

Legenda: ✅ construído · ⬜ planejado

## Arquitetura

```mermaid
flowchart LR
    A[Goodreads Dataset UCSD<br/>Children + Young Adult] --> B[Ingestão em Python]
    C[Foto da estante ⬜] -.-> B
    D[Open Library API] --> B
    B --> E[(Bronze<br/>JSON bruto)]
    E --> F[Silver<br/>limpa e tipa]
    F --> G[Gold<br/>regras de negócio]
    G --> H[Servidor MCP<br/>Python]
    H --> I[Claude<br/>conversa e recomenda]
    G -.-> J[Aplicação web ⬜]
```

Regra central: **o MCP e a aplicação leem só da gold**. Nenhuma regra de negócio fica no código do servidor.

## Camadas

| Camada | Dataset | Materialização | O que tem | Regra |
| --- | --- | --- | --- | --- |
| Bronze | `bronze` | tabela | A linha do arquivo inteira em `payload` (JSON), com metadados de carga | Nada é interpretado: se a fonte mudar, a ingestão não quebra |
| Silver | `silver` | view | Campos extraídos, tipados e limpos, uma view por entidade da fonte | Espelho fiel da fonte: limpa e documenta, não decide |
| Gold | `gold` | tabela | Regras de negócio, uma linha por obra | É o que o MCP lê |

A macro `generate_schema_name` faz o dbt gravar exatamente nos datasets `silver` e `gold`.

## Fontes

| Fonte | Papel | Status |
| --- | --- | --- |
| Goodreads Dataset (UCSD), recortes Children e Young Adult | Catálogo e histórico de leitores (dados de 2017, uso acadêmico) | ✅ livros e autores carregados |
| UCSD, interações | Quem leu o quê e com que nota: base da recomendação | ⬜ |
| Foto da estante | Entrada do leitor: o app lê os títulos da imagem | ⬜ |
| Open Library API | Completa o catálogo com livros que não estão no UCSD (lançamentos depois de 2017) | ✅ busca por autor ou título, com sinopse |
| Kindle | Nova fonte de histórico | ⬜ |

## Modelo de dados construído

### Bronze

| Tabela | Grão | Colunas |
| --- | --- | --- |
| `raw_ucsd_books_children` | 1 linha do arquivo | `payload`, `ds_arquivo_origem`, `id_carga`, `dt_carga` |
| `raw_ucsd_books_young_adult` | 1 linha do arquivo | idem |
| `raw_ucsd_authors` | 1 linha do arquivo | idem |
| `raw_openlibrary_search` | 1 obra por busca (append) | `payload`, `ds_termo_busca`, `id_carga`, `dt_carga` |
| `raw_openlibrary_works` | 1 obra por consulta (append) | `payload`, `id_obra_openlibrary`, `id_carga`, `dt_carga` |

### Silver

| Modelo | Grão | Destaques |
| --- | --- | --- |
| `stg_ucsd__books` | 1 edição (`id_livro`) | Junta os dois recortes; um livro nos dois vira uma linha com `fl_infantil` e `fl_jovem_adulto` |
| `stg_ucsd__authors` | 1 autor | Nome, nota média e avaliações do autor |
| `stg_ucsd__book_authors` | 1 livro × autor | Ponte com papel (autor, ilustrador...) e ordem |
| `stg_ucsd__book_shelves` | 1 livro × estante | Estantes criadas pelos leitores (`popular_shelves`) e quantos usaram cada uma |
| `genero_estante` (seed) | 1 estante × gênero | De-para aprovado de estante para 14 gêneros em português |
| `stg_openlibrary__works` | 1 obra da Open Library | Junta a busca com o `/works` (sinopse); fica a carga mais recente; série tirada do assunto; `fl_box_set` |
| `genero_assunto` (seed) | 1 assunto × gênero | De-para de assunto da Open Library para os mesmos gêneros |

Achados da fonte, mantidos como aviso (`severity: warn`) e documentados no modelo: 5 autores sem nome e 1 livro sem título.

### Gold: `dim_obra`

Uma linha por **obra**, juntando as duas fontes (`ds_fonte`). No Goodreads cada edição é um livro diferente: sem esse grão, a mesma obra apareceria várias vezes na recomendação. 214.812 edições viram 113.642 obras. Obras da Open Library entram quando não casam com o UCSD pelo ISBN.

O porquê e a evidência de cada regra estão em [regras-de-negocio.md](regras-de-negocio.md).

| Coluna | Regra |
| --- | --- |
| `id_obra`, `id_livro_representante` | Edição representante = a mais avaliada; desempate: tem sinopse, depois menor `id_livro` |
| `ds_titulo`, `ds_descricao`, `ds_url_capa` | Da edição representante |
| `ds_serie`, `nr_volume_serie` | Extraídos do título, ex.: "Caraval (Caraval, #1)" |
| `ds_autores`, `ds_colaboradores`, `ds_autor_principal`, `vlr_nota_media_autor` | Autores separados de colaboradores (ilustrador, tradutor...) |
| `ds_generos`, `ds_genero_principal` | Estantes somadas por gênero; entra o gênero com ≥ 10% dos leitores do maior gênero da obra e ≥ 5 leitores |
| `fl_romantasia` | Tem Fantasia e Romance |
| `qt_avaliacoes` | Soma das edições |
| `vlr_nota_media` | Média ponderada pelas avaliações das edições |
| `fl_avaliacao_confiavel` | 50 avaliações ou mais |
| `ds_faixa_nota` | Excelente ≥ 4,20 · Muito boa ≥ 4,00 · Boa ≥ 3,70 · Regular · Sem nota (cortes tirados dos decis das notas) |
| `fl_infantil`, `fl_jovem_adulto` | Verdadeiro se pelo menos uma edição for do recorte |
| `fl_apto_recomendacao` | Tem título e sinopse (88% das obras; 92,5% no jovem adulto) |

Cada regra foi decidida depois de uma consulta de validação. Exemplos: 97,5% das obras com várias edições têm a mesma nota em todas (a nota já é da obra), mas só 94 têm a mesma quantidade de avaliações (a quantidade é de cada edição, por isso a soma).

## Modelo de dados planejado

| Camada | Modelo | Grão | Ideia |
| --- | --- | --- | --- |
| Silver | `stg_ucsd__interactions` | 1 interação | Leitor × livro, com nota |
| Gold | `dim_leitor` | 1 leitor | Leitores UCSD e leitores reais do app (ids anônimos) |
| Gold | `fct_interacao` (incremental) | 1 evento | lido, avaliado, abandonado, recomendado, aceito, recusado: a resposta à recomendação volta como evento |
| Silver | `int_` de features | 1 obra ou leitor por data | Cálculos intermediários, **point-in-time** (só usam eventos anteriores à data, para não vazar o futuro na avaliação) |
| Gold | `rec_proximo_livro` | 1 obra recomendada por leitor | Top N com o motivo |

## Lógica de recomendação

**Estado atual:** o projeto ainda não tem modelo de recomendação próprio. Hoje o Claude escolhe o próximo livro raciocinando sobre o que as ferramentas do MCP devolvem da gold. O plano abaixo substitui essa escolha por um modelo, e o Claude passa a só explicar a recomendação.

Plano:

1. Perfil do leitor: embeddings das sinopses das obras lidas, ponderados pela nota.
2. Candidatos: similaridade de cosseno com as obras aptas da gold.
3. Filtros: remove o que já foi lido ou recusado; próximo volume da série tem prioridade.
4. Motivo: um LLM explica a recomendação a partir das obras lidas mais parecidas.

Leitor sem histórico: escolhe gêneros e recebe as obras de nota confiável mais bem avaliadas neles.

Avaliação offline: esconder as últimas leituras de cada leitor e medir precision@k e cobertura do catálogo.

## Servidor MCP

Escrito em Python com o SDK oficial de MCP. O agente (Claude) escolhe a ferramenta e preenche os parâmetros; o servidor só executa SQL fixo e parametrizado na gold. O texto do usuário entra como parâmetro, nunca colado no SQL.

| Ferramenta | Status | O que faz |
| --- | --- | --- |
| `buscar_obra` | ✅ | Busca por termo no título ou na sinopse |
| `livros_do_autor` | ✅ | Busca por nome do autor |
| Busca por gênero e por nota | ⬜ | Usa `ds_generos`, `fl_romantasia` e `ds_faixa_nota` |
| `recomendar`, `registrar_leitura` | ⬜ | Dependem das interações |

As ferramentas só devolvem obras aptas, com as de nota confiável primeiro, e limitam a resposta (5 por padrão, 20 no máximo).

## Qualidade e engenharia

| Prática | Como aparece | Status |
| --- | --- | --- |
| SDD | Spec escrita antes do código, com critérios de aceite (`docs/`) | ✅ |
| Testes Python | pytest no download, na carga e no servidor MCP | ✅ |
| Lint | ruff | ✅ |
| Testes dbt | `unique`, `not_null`, `relationships`, `accepted_values`; achados da fonte como `warn` | ✅ |
| Git | Branch por funcionalidade, PR, ruleset na `main` | ✅ |
| CI | GitHub Actions a cada PR: ruff e pytest | ✅ |
| dbt no CI | `dbt build` a cada PR | ⬜ |
| Contratos | `contract: enforced` na gold | ⬜ |

## Roadmap

| Bloco | Status |
| --- | --- |
| Fundação: repositório, ambiente, CI, spec | ✅ |
| Catálogo: UCSD e Open Library → bronze, silver e gold | ✅ |
| Entrega: MCP lendo da gold | ✅ primeira versão |
| Orquestração: Airflow local com DAG ingestão → dbt build | ⬜ |
| Histórico do leitor: foto da estante, registrar leitura, Kindle | ⬜ |
| Recomendação: embeddings, recomendar, busca por gênero e nota, avaliação offline | ⬜ |
| Qualidade: dbt no CI, dev e prod, contratos, desempenho | ⬜ |
| Demonstração: aplicação web | ⬜ |
