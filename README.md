# Qual o Próximo?

Plataforma de recomendação de livros construída de ponta a ponta: ingestão de fontes variadas, modelagem em dbt, feature store, avaliação offline e entrega da recomendação para um agente de IA via MCP.

O foco do projeto é a **camada de dados**: modelo de eventos, features point-in-time, testes, contratos e CI. O algoritmo de recomendação é propositalmente simples (similaridade de embeddings).

## Arquitetura

```
Fontes (dataset UCSD, Google Books, foto da estante)
  → Ingestão em Python → BigQuery (raw)
  → dbt: staging → core → features → serving
  → Servidor MCP → Claude como agente
```

Documento completo de arquitetura e modelo de dados: [docs/arquitetura.md](docs/arquitetura.md)
Spec da fase atual: [docs/spec-fase-1.md](docs/spec-fase-1.md)

## Estrutura

| Pasta | Conteúdo |
| --- | --- |
| `docs/` | Specs (SDD) e decisões de arquitetura |
| `ingestao/` | Scripts Python de ingestão |
| `dbt/` | Projeto dbt (staging, core, features, serving) |
| `mcp_server/` | Servidor MCP (fase 3) |
| `tests/` | Testes pytest |
| `data/` | Arquivos locais, fora do Git |

## Stack

- BigQuery (sandbox)
- dbt Core 1.12 + dbt-bigquery
- Python 3.13
- pytest, ruff
- GitHub Actions

## Como rodar

```powershell
py -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
gcloud auth application-default login
cd dbt
dbt debug
```

## Roadmap

- [x] Fase 0: desenho, repositório e ambiente
- [ ] Fase 1: ingestão e camadas staging/core
  - [x] R1: download do dataset UCSD
  - [x] R2: carga na raw do BigQuery (livros e autores)
  - [x] R3: dicionário da fonte
  - [x] R4: staging (livros, autores e ponte livro-autor)
  - [ ] R5/R6: foto da estante e casamento com o catálogo
  - [ ] R7: camada core (dim_obra, fct_interacao)
  - [ ] R8: dbt no CI
- [ ] Fase 2: features, recomendação e avaliação offline
- [ ] Fase 3: servidor MCP
  - [x] Primeira versão: buscar_obra e livros_do_autor consultando o staging
  - [ ] recomendar, buscar_historico e registrar_leitura
- [ ] Fase 4: Kindle
- [ ] Fase 5: séries (novo domínio)

## Dados

Os dados de leitores usam o [Goodreads Datasets (UCSD)](https://mengtingwan.github.io/data/goodreads.html), de uso acadêmico. Nenhum dado pessoal identificável é versionado neste repositório.