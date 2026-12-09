# Qual o Próximo?

Plataforma de recomendação de livros construída de ponta a ponta: ingestão em Python, camadas bronze, silver e gold no BigQuery com dbt, e entrega para um agente de IA via MCP.

O foco do projeto é a **camada de dados**: regras de negócio decididas com dados, testes, CI e um servidor MCP que lê só da gold. O algoritmo de recomendação é propositalmente simples.

## Arquitetura

```
Dataset UCSD (Goodreads: Children + Young Adult) + API da Open Library
  → Ingestão em Python → BigQuery bronze (JSON bruto)
  → dbt: silver (views limpas) → gold (dim_obra, regras de negócio)
  → Servidor MCP (lê só da gold) → Claude como agente
```

Documento completo de arquitetura e modelo de dados: [docs/arquitetura.md](docs/arquitetura.md)
Spec da fase atual: [docs/spec-fase-1.md](docs/spec-fase-1.md)
Regras de negócio, com a evidência de cada decisão: [docs/regras-de-negocio.md](docs/regras-de-negocio.md)

## Estrutura

| Pasta | Conteúdo |
| --- | --- |
| `docs/` | Specs (SDD) e decisões de arquitetura |
| `ingestao/` | Scripts Python de ingestão |
| `dbt/` | Projeto dbt (silver e gold) |
| `mcp_server/` | Servidor MCP |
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
- [ ] Fase 1: ingestão e camadas bronze, silver e gold
  - [x] R1: download do dataset UCSD
  - [x] R2: carga na bronze do BigQuery (livros Children e Young Adult, autores)
  - [x] R3: dicionário da fonte
  - [x] R4: silver (livros, autores, ponte livro-autor e estantes)
  - [x] R6a: Open Library (busca, sinopse e casamento com o UCSD por ISBN)
  - [ ] R5: foto da estante
  - [x] R7: gold `dim_obra` (uma linha por obra, gêneros, romantasia, faixa de nota, apto a recomendar)
  - [ ] R8: dbt no CI
- [ ] Fase 2: features, recomendação e avaliação offline
- [ ] Fase 3: servidor MCP
  - [x] buscar_obra e livros_do_autor lendo da gold
  - [ ] busca por gênero e nota
  - [ ] recomendar e registrar_leitura
- [ ] Fase 4: Kindle
- [ ] Fase 5: aplicação web de demonstração

## Dados

Os dados de leitores usam o [Goodreads Datasets (UCSD)](https://mengtingwan.github.io/data/goodreads.html), de uso acadêmico. Nenhum dado pessoal identificável é versionado neste repositório.