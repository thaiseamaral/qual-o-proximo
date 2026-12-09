# Spec — Fase 1: ingestão e camadas de dados

Status: em andamento. R1 a R4 e a primeira versão do R7 concluídos; R5, R6 e as interações pendentes. Cada critério é marcado [x] quando o PR correspondente é mergeado.

## Mudanças em relação ao plano original

| Plano | Como ficou | Por quê |
| --- | --- | --- |
| Camadas raw, staging e core | **bronze, silver e gold** (datasets com esses nomes) | Arquitetura medalhão; a gold é a única camada lida pelo MCP |
| Só o recorte Children | **Children + Young Adult** | O público-alvo lê jovem adulto (romance e fantasia) |
| Grão por livro | **Grão por obra** na gold (`dim_obra`) | Cada edição é um livro no Goodreads; sem isso a mesma obra se repete |
| Interações na fase 1 | Adiadas | Primeiro o catálogo confiável; interações entram com a recomendação |
| Sandbox sem DML | Cargas com `WRITE_TRUNCATE` | Incremental (`MERGE`) só quando houver faturamento |
Autora: Thaise Amaral

## 1. Objetivo

Ter, no BigQuery, uma base confiável de **obras** e **interações de leitores**, vinda de duas fontes:

1. O recorte **Children** do Goodreads Dataset (UCSD): milhares de leitores com histórico real.
2. A **foto da estante** de uma leitora real (`leitora_01`), que entra como cliente nova.

Ao final da fase 1, as tabelas `dim_obra`, `dim_obra_livro`, `dim_leitor` e `fct_interacao` existem, são testadas e são reconstruídas do zero por um único comando.

## 2. Fora do escopo

- Embeddings, features e recomendação (fase 2)
- Servidor MCP (fase 3)
- Destaques do Kindle (fase 4)
- Séries (fase 5)

## 3. Fontes

| Fonte | Conteúdo | Volume | Formato |
| --- | --- | --- | --- |
| UCSD `goodreads_books_children.json.gz` | Metadados dos livros | 124.082 livros | JSON por linha, gzip |
| UCSD `goodreads_interactions_children.json.gz` | Leitor × livro (estante, leitura, nota) | 10.059.349 interações | JSON por linha, gzip |
| Foto da estante | Imagem com as lombadas | 1 foto por envio | JPG/PNG |
| Google Books API | Metadados para casar livros da foto | sob demanda | JSON |

Origem dos dados UCSD: https://cseweb.ucsd.edu/~jmcauley/datasets/goodreads.html (uso acadêmico, sem redistribuição). Os arquivos ficam em `data/`, fora do Git.

## 4. Decisões de arquitetura

| # | Decisão | Motivo |
| --- | --- | --- |
| D1 | A camada **raw guarda o JSON inteiro** em uma coluna `payload` (STRING), mais metadados de carga. A extração de campos acontece no staging. | Não depender do schema da fonte na ingestão. Se a fonte mudar, só o staging muda, e o dado bruto fica preservado para reprocessar. |
| D2 | Toda tabela raw tem `ds_arquivo_origem`, `dt_carga` e `id_carga`. | Rastreabilidade: saber de qual arquivo e de qual execução veio cada linha. |
| D3 | `id_obra` = hash de `tp_obra` + identificador da fonte. | A mesma obra vinda de fontes diferentes converge para um id só. |
| D4 | `fct_interacao` é **incremental** no dbt. | Interações só crescem; reprocessar tudo a cada execução é desperdício. |
| D5 | A leitora real aparece só como `leitora_01`. Nome, foto e dados pessoais não vão para o Git. | Privacidade. O repositório é público. |
| D6 | A foto é lida por um modelo de visão via API, que devolve JSON com título e autor. Não treinamos modelo. | O valor está na ingestão e no casamento com o catálogo, não no modelo. |

## 5. Requisitos e critérios de aceite

### R1 — Download dos arquivos UCSD

Script `ingestao/baixar_ucsd.py` baixa os dois arquivos do recorte Children para `data/ucsd/`.

- [x] Rodar o script duas vezes não baixa de novo o que já existe.
- [x] Se o download falhar, o erro é registrado em log e o script termina com código diferente de 0.

### R2 — Carga raw do UCSD

Script `ingestao/carregar_ucsd.py` carrega os arquivos em `raw.raw_ucsd_books` e `raw.raw_ucsd_interactions`.

Colunas de cada tabela raw: `payload` (STRING com a linha JSON), `ds_arquivo_origem`, `id_carga`, `dt_carga`.

- [x] Quantidade de linhas na raw = quantidade de linhas do arquivo (validado e registrado em log).
- [x] Rodar a carga duas vezes com o mesmo arquivo não duplica linhas.
- [x] Teste pytest para a função que lê o arquivo, usando um arquivo pequeno de exemplo em `tests/fixtures/`.

### R3 — Validação dos campos da fonte (primeira tarefa depois da carga)

Os nomes dos campos dos JSONs não estão documentados na página da fonte. Antes de escrever o staging:

- [x] Rodar uma query que lista as chaves JSON presentes em uma amostra da raw e a % de preenchimento de cada uma.
- [x] Registrar o resultado em `docs/dicionario-ucsd.md`.
- [x] O staging só usa campos que aparecem nesse dicionário.

### R4 — Staging

Modelos `stg_ucsd__books` e `stg_ucsd__interactions`: extraem os campos do `payload`, com tipos corretos e nomes no padrão do projeto (`id_`, `ds_`, `dt_`, `qt_`, `vlr_`, `fl_`).

- [x] Uma linha por livro em `stg_ucsd__books` (teste `unique` + `not_null` no id do livro).
- [x] Datas convertidas para DATE/TIMESTAMP; texto vazio vira NULL.
- [ ] Nota fora do intervalo válido é tratada e o critério fica documentado no modelo.

### R5 — Ingestão da foto da estante

Script `ingestao/ler_foto_estante.py`: recebe uma imagem, chama a API de visão e grava o resultado em `raw.raw_foto_estante`.

Colunas: `payload` (JSON devolvido pela API), `id_leitor`, `ds_arquivo_origem`, `id_carga`, `dt_carga`. A imagem não é versionada.

- [ ] O retorno da API é validado com Pydantic (lista de livros com título e autor; autor pode faltar).
- [ ] Se a API falhar ou devolver JSON inválido, nada é gravado e o erro é registrado.
- [ ] Teste pytest com uma resposta de API simulada (sem chamar a API de verdade no CI).

### R6 — Casamento dos livros da foto com o catálogo

Cada livro lido na foto precisa virar um `id_obra`. Ordem de tentativa:

1. ISBN, quando a API do Google Books devolver um que exista no catálogo
2. Título + autor normalizados (sem acento, minúsculas, sem pontuação)
3. Sem casamento: o livro entra como obra nova, com `ds_fonte` = foto

- [ ] Toda linha da foto termina com um `id_obra`.
- [ ] Uma tabela `int_casamento_foto` mostra, para cada livro, por qual regra ele casou (ISBN, título+autor ou novo).
- [ ] A taxa de casamento por regra é registrada. É um indicador de qualidade, não um teste que falha.

### R7 — Gold

Primeira versão entregue: `gold.dim_obra`, uma linha por obra, com as regras de negócio documentadas em `docs/arquitetura.md`. A tabela abaixo é o plano completo, que depende das interações.

| Modelo | Grão | Origem |
| --- | --- | --- |
| `dim_obra` | 1 obra | UCSD + livros novos da foto |
| `dim_obra_livro` | 1 livro | atributos específicos de livro |
| `dim_leitor` | 1 leitor | leitores UCSD + `leitora_01` |
| `fct_interacao` | 1 evento | interações UCSD + livros da foto (evento `lido`) |

- [ ] `unique` + `not_null` nas chaves de todas as tabelas.
- [ ] `relationships`: todo `id_obra` e `id_leitor` da fato existe nas dimensões.
- [ ] `accepted_values` em `tp_obra` e `tp_evento`.
- [ ] `fct_interacao` é incremental e uma segunda execução sem dados novos não altera a contagem de linhas.

### R8 — Engenharia

- [x] `ruff check` sem erros.
- [x] `pytest` passando.
- [x] GitHub Actions roda ruff e pytest a cada PR.
- [x] Cada requisito acima entra em um PR próprio.
- [ ] `dbt build` no CI.

## 6. Definição de pronto da fase 1

- `dbt build` roda do zero sem erro e com todos os testes passando.
- A `leitora_01` aparece na `fct_interacao` com os livros da foto.
- O README mostra como reproduzir a fase 1.

## 7. Questões em aberto

- Usar o recorte Children inteiro (10 milhões de interações) ou uma amostra? Decidir depois de medir o tamanho da raw no BigQuery.
- Qual API de visão usar para a foto (custo por imagem).
- No sandbox, as tabelas expiram em 60 dias: aceitar e recriar com `dbt build`, ou ativar o faturamento.
