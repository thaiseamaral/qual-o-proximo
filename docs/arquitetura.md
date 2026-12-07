# Arquitetura e modelo de dados

O Qual o Próximo? é uma plataforma de recomendação de livros: o leitor monta o histórico de leitura (foto da estante, Kindle, bases públicas) e recebe o próximo livro com o motivo. Depois, o mesmo motor passa a recomendar séries.

O foco do projeto é a camada de dados e a engenharia: fontes únicas, feature store, testes, contratos e entrega da recomendação para um agente de IA via MCP. O algoritmo é propositalmente simples.

## Arquitetura

```mermaid
flowchart TB
    subgraph Fontes
        A[Goodreads Dataset UCSD]
        B[Google Books API]
        C[Foto da estante]
        D[Kindle - fase 4]
        E[TMDB séries - fase 5]
    end

    F[Ingestão em Python] --> G[(BigQuery raw)]
    A --> F
    B --> F
    C --> F
    D -.-> F
    E -.-> F

    subgraph dbt["dbt: testes e contratos em cada camada"]
        H[Staging<br/>limpa e tipa] --> I[Core<br/>obras e eventos]
        I --> J[Features<br/>leitor e obra]
        J --> K[Serving<br/>top n e motivo]
    end

    G --> H
    K --> L[Servidor MCP<br/>4 ferramentas em Python]
    L --> M[Claude como agente<br/>conversa e recomenda]
    L -. novas leituras voltam para o core .-> I
```

Tudo o que o agente recebe passa pelas camadas testadas do dbt, e as respostas do leitor voltam para o core como novos eventos.

## Fontes

| Fonte | Papel | Fase |
| --- | --- | --- |
| Goodreads Dataset (UCSD), recorte Children | Milhares de leitores com histórico real: volume, avaliação offline, cold start | 1 |
| Foto da estante | Leitora real entrando como cliente nova (`leitora_01`) | 1 |
| Google Books API | Metadados para casar os livros da foto com o catálogo | 1 |
| Destaques e sessões do Kindle | Nova fonte de histórico | 4 |
| TMDB API | Séries, novo domínio | 5 |

## Modelo de dados

O modelo tem cinco camadas e um único grão por tabela. Toda obra é genérica (`tp_obra`), então série entra depois sem mudar nenhuma tabela existente.

| Camada | Tabela | Grão | Colunas principais |
| --- | --- | --- | --- |
| raw | `raw_ucsd_books` | 1 linha do arquivo | `payload` (JSON), `ds_arquivo_origem`, `id_carga`, `dt_carga` |
| raw | `raw_ucsd_interactions` | 1 linha do arquivo | `payload` (JSON), `ds_arquivo_origem`, `id_carga`, `dt_carga` |
| raw | `raw_foto_estante` | 1 resposta da API por foto | `payload` (JSON), `id_leitor`, `ds_arquivo_origem`, `id_carga`, `dt_carga` |
| staging | `stg_ucsd__books` | 1 livro | campos extraídos do `payload`, tipados e limpos |
| staging | `stg_ucsd__interactions` | 1 interação | campos extraídos do `payload`, tipados e limpos |
| core | `dim_obra` | 1 obra | `id_obra`, `tp_obra`, `ds_titulo`, `ds_autor`, `ds_genero_principal`, `ds_sinopse`, `nr_ano_publicacao`, `ds_idioma`, `ds_fonte` |
| core | `dim_obra_livro` | 1 livro | `id_obra`, `cd_isbn13`, `qt_paginas`, `ds_editora` |
| core | `dim_leitor` | 1 leitor | `id_leitor`, `dt_cadastro` |
| core | `fct_interacao` (incremental) | 1 evento | `id_interacao`, `id_leitor`, `id_obra`, `tp_evento`, `vlr_nota`, `dt_evento`, `ds_origem`, `dt_carga` |
| features | `ft_obra` | 1 obra por data de referência | `id_obra`, `dt_referencia`, `vec_embedding`, `qt_leitores`, `vlr_nota_media` |
| features | `ft_leitor` | 1 leitor por data de referência | `id_leitor`, `dt_referencia`, `vec_perfil`, `ds_generos_preferidos`, `qt_obras_lidas`, `vlr_nota_media` |
| serving | `srv_recomendacao` | 1 obra recomendada por leitor por geração | `id_leitor`, `id_obra`, `nr_rank`, `vlr_score`, `ds_motivo`, `dt_geracao`, `ds_versao_modelo` |

Os campos exatos do staging dependem do dicionário da fonte, validado na fase 1 (`docs/dicionario-ucsd.md`).

Regras do modelo:

- A camada raw guarda o JSON inteiro. A extração de campos acontece no staging, então uma mudança na fonte não quebra a ingestão.
- `id_obra` = hash de `tp_obra` + identificador da fonte. A mesma obra vinda de duas fontes vira um único id.
- `tp_evento` aceita: lido, avaliado, abandonado, quero_ler, recomendado, aceito, recusado. A recomendação e a resposta do leitor voltam para a mesma `fct_interacao`, e é isso que fecha o feedback loop.
- Features são **point-in-time**: `ft_leitor` numa `dt_referencia` só usa eventos com `dt_evento` anterior a ela. Isso evita vazar o futuro na avaliação.
- Atributos específicos de cada tipo ficam em tabelas próprias (`dim_obra_livro`, depois `dim_obra_serie`). A `dim_obra` não ganha colunas que só servem para um tipo.
- Leitores reais aparecem só com ids anônimos (`leitora_01`). Nenhum dado pessoal é versionado.

## Lógica de recomendação

A recomendação é propositalmente simples: similaridade entre o perfil do leitor e cada obra. O valor do projeto está nos dados que alimentam essa conta.

1. **Perfil do leitor:** `vec_perfil` = média dos embeddings das obras lidas, ponderada pela nota.
2. **Geração de candidatos:** similaridade de cosseno entre `vec_perfil` e o `vec_embedding` de cada obra, em SQL no BigQuery.
3. **Filtros:** remove o que já foi lido, abandonado ou recusado.
4. **Diversidade:** no máximo 2 obras do mesmo autor no top 10.
5. **Motivo:** um LLM recebe as 3 obras lidas mais parecidas com a recomendada e escreve o porquê em `ds_motivo`.

**Cold start** (leitor sem histórico): o leitor escolhe 3 gêneros e recebe as obras com maior `vlr_nota_media` nesses gêneros.

**Avaliação offline:** esconder as últimas leituras de cada leitor, gerar as recomendações com as features de antes delas e medir:

- **precision@k:** das k recomendadas, quantas o leitor de fato leu depois
- **cobertura do catálogo:** quantas obras diferentes aparecem nas recomendações

## Servidor MCP

O servidor MCP é a camada de entrega: o Claude chama as ferramentas e conversa com o leitor. Ele é escrito em Python com o SDK oficial de MCP e só lê das camadas core, features e serving, nunca da raw.

| Ferramenta | Entrada | O que devolve | Tabela de origem |
| --- | --- | --- | --- |
| `buscar_historico` | `id_leitor`, limite | Obras lidas com nota e data | `fct_interacao` + `dim_obra` |
| `buscar_obra` | título ou ISBN | Dados da obra; se não existe, consulta o Google Books e grava na raw | `dim_obra` |
| `registrar_leitura` | `id_leitor`, `id_obra`, `tp_evento`, nota | Confirmação do evento gravado | grava em `fct_interacao` |
| `recomendar` | `id_leitor`, n, filtro de gênero opcional | Top n com `vlr_score` e `ds_motivo` | `srv_recomendacao` |

Cada ferramenta tem contrato fixo de entrada e saída (Pydantic). Se o schema de uma tabela mudar, o teste do contrato quebra antes de o agente receber dado errado.

## Qualidade e engenharia

| Prática | Como aparece no projeto |
| --- | --- |
| SDD | Spec de cada fase escrita antes do código, com critérios de aceite (`docs/`) |
| Python com boas práticas | Módulos pequenos, tipagem, Pydantic, logs, retry nas chamadas de API |
| Testes Python | pytest na leitura dos arquivos, no casamento com o catálogo e nos contratos do MCP |
| Testes dbt | `unique` e `not_null` nas chaves, `relationships` entre fato e dimensões, `accepted_values` em `tp_evento` |
| Contratos | `contract: enforced` nos modelos de features e serving |
| Git | Branch por funcionalidade, PRs pequenos, commits descritivos |
| CI | GitHub Actions a cada PR: ruff, pytest e `dbt build` num dataset de teste |
| Documentação | `dbt docs` com descrição de cada coluna |

## Escalar para séries

Adicionar séries testa se a plataforma escala para um domínio novo sem retrabalho.

O que muda:

- Nova fonte: TMDB API, com `raw_tmdb` e `stg_tmdb__series`
- Nova tabela específica: `dim_obra_serie` (temporadas, episódios, plataforma)
- `dim_obra` passa a receber linhas com `tp_obra` = serie

O que não muda: `fct_interacao`, `ft_leitor`, `srv_recomendacao`, as ferramentas MCP e a lógica de similaridade. Como livro e série ficam no mesmo espaço de embeddings, a recomendação cruzada ("gostou deste livro, então veja esta série") sai sem código novo.

## Roadmap

1. **Fase 0, desenho:** arquitetura, spec da fase 1, repositório e ambiente.
2. **Fase 1, dados:** ingestão do UCSD e da foto da estante, casamento com o catálogo, staging e core com testes. CI rodando.
3. **Fase 2, features:** embeddings, `ft_obra` e `ft_leitor` point-in-time, `srv_recomendacao` e avaliação offline.
4. **Fase 3, entrega:** servidor MCP com as 4 ferramentas, conectado ao Claude.
5. **Fase 4, novas fontes:** Kindle.
6. **Fase 5, novo domínio:** séries pela TMDB e recomendação cruzada.
